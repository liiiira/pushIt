"""Delete everywhere (docs/API.md §4.6, Deletion; spec F8).

Locks, as publishing takes them: the post, then its targets, then the job.
Nothing is locked while a platform is called.
"""

import datetime as dt
import uuid
from collections.abc import Callable
from functools import partial

from django.db import transaction
from django.db.models import Q
from django.utils import timezone

from pushit.core.choices import Platform
from pushit.core.errors import NotFound, ValidationFailed
from pushit.platforms.adapter import PlatformError
from pushit.platforms.capabilities import capability_of
from pushit.platforms.choices import DeleteMethod, TargetFailureReason
from pushit.platforms.registry import adapter_for
from pushit.posts.choices import TargetStatus
from pushit.posts.models import Post, PostTarget
from pushit.posts.selectors import found
from pushit.posts.services import delete_post
from pushit.publishing.calls import Retry, credentials_of
from pushit.publishing.choices import DeletionOutcome
from pushit.publishing.models import DeletionJob, DeletionStep
from pushit.users.models import User

# Delete calls per step before a network error fails it.
MAX_ATTEMPTS = 3
# A finished deletion still answers GET for this long.
KEPT_FOR = dt.timedelta(hours=24)
# How often a step looks again at a target still uploading.
UPLOAD_WAIT = dt.timedelta(minutes=1)
_UNSETTLED = (DeletionOutcome.PENDING, DeletionOutcome.AWAITING_USER)


def start_deletion(
    user: User, post_id: uuid.UUID, *, queue: Callable[[uuid.UUID], None]
) -> list[DeletionStep]:
    """Makes a step per platform the post is still on; starting again
    restarts the failed steps and leaves the others. `queue` runs each
    automatic step once this commits."""
    with transaction.atomic():
        post = found(
            Post.objects.select_for_update(of=("self",))
            .filter(user=user, pk=post_id)
            .first()
        )
        if post.is_draft:
            message = "id: draft"
            raise ValidationFailed(message, fields={"id": ["draft"]})
        targets = list(post.targets.select_for_update())
        job, _ = DeletionJob.objects.get_or_create(
            post_id=post.pk, defaults={"user": user}
        )
        job = DeletionJob.objects.select_for_update().get(pk=job.pk)
        steps = {step.platform: step for step in job.steps.all()}
        for target in targets:
            step = steps.get(target.platform)
            if step is None and target.status != TargetStatus.REMOVED:
                step = steps[target.platform] = _new_step(job, post, target)
            elif step is not None and step.outcome == DeletionOutcome.FAILED:
                step.outcome = DeletionOutcome.PENDING
                step.attempts = 0
                step.save(update_fields=["outcome", "attempts", "updated_at"])
            else:
                continue
            if step.outcome == DeletionOutcome.PENDING:
                transaction.on_commit(partial(queue, step.pk))
        _finish_if_done(job, post)
    return _in_order(steps.values())


def steps_of(user: User, post_id: uuid.UUID) -> list[DeletionStep]:
    """Until a day after the deletion finished."""
    job = (
        DeletionJob.objects.filter(user=user, post_id=post_id)
        .filter(
            Q(finished_at__isnull=True) | Q(finished_at__gt=timezone.now() - KEPT_FOR)
        )
        .first()
    )
    if job is None:
        message = "No deletion was started."
        raise NotFound(message)
    return _in_order(job.steps.all())


def delete_step(step_id: uuid.UUID) -> Retry | None:
    """One delete call for an automatic step. Waits for an upload to settle;
    a target the platform has nothing for needs no call."""
    step = (
        DeletionStep.objects.select_related("job")
        .filter(pk=step_id, outcome=DeletionOutcome.PENDING)
        .first()
    )
    if step is None:
        return None
    target = (
        PostTarget.objects.filter(post_id=step.job.post_id, platform=step.platform)
        .select_related("account")
        .first()
    )
    if target is None:
        return None
    if target.status == TargetStatus.UPLOADING:
        return Retry(after=UPLOAD_WAIT)
    outcome = _delete_on_platform(step, target)
    if isinstance(outcome, Retry):
        return outcome
    _settle(step_id, outcome)
    return None


def _delete_on_platform(
    step: DeletionStep, target: PostTarget
) -> DeletionOutcome | Retry:
    if target.status == TargetStatus.REMOVED or not target.remote_id:
        return DeletionOutcome.REMOVED
    credentials = credentials_of(target)
    if credentials is None:
        return DeletionOutcome.FAILED
    step.attempts += 1
    step.save(update_fields=["attempts", "updated_at"])
    try:
        adapter_for(Platform(target.platform)).delete(credentials, target.remote_id)
    except PlatformError as error:
        if error.reason == TargetFailureReason.NETWORK and step.attempts < MAX_ATTEMPTS:
            return Retry(after=dt.timedelta(minutes=step.attempts))
        return DeletionOutcome.FAILED
    return DeletionOutcome.REMOVED


def confirm_step(post: Post, target: PostTarget) -> bool:
    """While a deletion is under way, confirm means the creator deleted it
    themselves: the step must be awaitingUser. Called with the post and the
    target locked. False when no deletion is under way."""
    job = (
        DeletionJob.objects.select_for_update()
        .filter(post_id=post.pk, finished_at__isnull=True)
        .first()
    )
    if job is None or not job.steps.filter(outcome__in=_UNSETTLED).exists():
        return False
    step = job.steps.filter(platform=target.platform).first()
    if step is None or step.outcome != DeletionOutcome.AWAITING_USER:
        message = "status: notWaiting"
        raise ValidationFailed(message, fields={"status": ["notWaiting"]})
    _resolve(step, post, target, DeletionOutcome.REMOVED)
    _finish_if_done(job, post)
    return True


def forget_finished_deletions() -> int:
    deleted, _ = DeletionJob.objects.filter(
        finished_at__lt=timezone.now() - KEPT_FOR
    ).delete()
    return deleted


def _new_step(job: DeletionJob, post: Post, target: PostTarget) -> DeletionStep:
    """Nothing posted there (scheduled, waiting for the creator to post, or
    failed with no post) is removed at once, whatever the method. A post the
    creator published themselves has no id pushIt can delete with: they
    delete it too."""
    method = capability_of(Platform(target.platform)).delete_method
    if target.status == TargetStatus.PUBLISHED and not target.remote_id:
        method = DeleteMethod.ASSISTED
    step = DeletionStep(job=job, platform=target.platform, method=method)
    nothing_posted = target.status in (
        TargetStatus.SCHEDULED,
        TargetStatus.AWAITING_USER,
    ) or (target.status == TargetStatus.FAILED and not target.remote_id)
    if nothing_posted:
        _resolve(step, post, target, DeletionOutcome.REMOVED)
    else:
        step.outcome = (
            DeletionOutcome.AWAITING_USER
            if method == DeleteMethod.ASSISTED
            else DeletionOutcome.PENDING
        )
        step.save()
    return step


def _settle(step_id: uuid.UUID, outcome: DeletionOutcome) -> None:
    """A pending step's result, with the post, target and job locked."""
    with transaction.atomic():
        step = DeletionStep.objects.select_related("job").get(pk=step_id)
        post = (
            Post.objects.select_for_update(of=("self",))
            .filter(pk=step.job.post_id)
            .first()
        )
        target = (
            PostTarget.objects.select_for_update()
            .filter(post_id=step.job.post_id, platform=step.platform)
            .first()
        )
        job = DeletionJob.objects.select_for_update().get(pk=step.job_id)
        step = DeletionStep.objects.select_for_update().get(pk=step_id)
        if step.outcome != DeletionOutcome.PENDING:
            return
        _resolve(step, post, target, outcome)
        _finish_if_done(job, post)


def _resolve(
    step: DeletionStep,
    post: Post | None,
    target: PostTarget | None,
    outcome: DeletionOutcome,
) -> None:
    step.outcome = outcome
    step.save()
    if outcome == DeletionOutcome.REMOVED and target is not None:
        target.status = TargetStatus.REMOVED
        target.save(update_fields=["status"])
        if post is not None:
            post.save(update_fields=["updated_at"])


def _finish_if_done(job: DeletionJob, post: Post | None) -> None:
    """Every step removed: the post goes, with its video unless another post
    or draft uses it."""
    if job.steps.exclude(outcome=DeletionOutcome.REMOVED).exists():
        return
    job.finished_at = timezone.now()
    job.save(update_fields=["finished_at", "updated_at"])
    if post is not None:
        delete_post(post)


def _in_order(steps) -> list[DeletionStep]:
    order = list(Platform)
    return sorted(steps, key=lambda step: order.index(Platform(step.platform)))

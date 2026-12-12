"""Publishing tasks (docs/BACKEND.md §5): the tick, each platform call,
statistics, lateness alerts and deletions."""

import uuid

from celery import shared_task

from pushit.publishing import deletion, lateness, pipeline, stats


@shared_task
def tick() -> None:
    """Every minute (beat). Each step commits before its tasks are queued,
    so a worker never sees a target in its old state. Processing posts are
    asked about first, so a platform gets at least a minute before the first
    question."""
    for target_id in pipeline.processing_targets():
        refresh_status.delay(str(target_id))
    for target_id in pipeline.stuck_uploads():
        publish_target.delay(str(target_id))
    for target_id in pipeline.take_due_targets():
        publish_target.delay(str(target_id))


@shared_task
def alert_late_targets() -> None:
    """Every minute (beat)."""
    lateness.alert_late_targets()


@shared_task
def publish_target(target_id: str) -> None:
    retry = pipeline.publish(uuid.UUID(target_id))
    if retry is not None:
        publish_target.apply_async((target_id,), countdown=retry.after.total_seconds())
    _first_stats_soon(target_id)


@shared_task
def refresh_status(target_id: str) -> None:
    pipeline.refresh_status(uuid.UUID(target_id))
    _first_stats_soon(target_id)


def _first_stats_soon(target_id: str) -> None:
    """A post that has just gone live gets its numbers a minute later, not at
    the next hourly run. Asking twice does no harm."""
    if stats.first_stats_due(uuid.UUID(target_id)):
        refresh_stats.apply_async(
            (target_id,), countdown=stats.FIRST_AFTER.total_seconds()
        )


@shared_task
def refresh_all_stats() -> None:
    """Every hour (beat)."""
    for target_id in stats.stats_due():
        refresh_stats.delay(str(target_id))


@shared_task
def refresh_stats(target_id: str) -> None:
    stats.refresh_stats(uuid.UUID(target_id))


@shared_task
def delete_on_platform(step_id: str) -> None:
    retry = deletion.delete_step(uuid.UUID(step_id))
    if retry is not None:
        delete_on_platform.apply_async(
            (step_id,), countdown=retry.after.total_seconds()
        )


def queue_deletion_step(step_id: uuid.UUID) -> None:
    delete_on_platform.delay(str(step_id))


@shared_task
def forget_finished_deletions() -> None:
    """Daily (beat)."""
    deletion.forget_finished_deletions()

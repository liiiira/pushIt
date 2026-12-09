"""Late targets (spec R4): the operators hear of them."""

import datetime as dt

from django.db.models import Q, QuerySet
from django.utils import timezone

from pushit.core.alerts import alert_operators
from pushit.posts.choices import TargetStatus
from pushit.posts.models import PostTarget

# Late (spec R4): still scheduled this long after its time; still uploading
# (past every attempt and the last look) or processing, these long after it.
LATE_AFTER = dt.timedelta(minutes=5)
UPLOAD_LATE_AFTER = dt.timedelta(hours=1)
PROCESSING_LATE_AFTER = dt.timedelta(hours=6)
# Late targets one alert lists; it gives the count of all of them.
ALERT_LISTS = 10


def late_targets() -> QuerySet[PostTarget]:
    """Not started, or never finishing, well after their time (spec R4).
    Assisted targets that reached awaitingUser wait for the creator: not late.
    Retrying sets the time again, so it counts from the retry."""
    now = timezone.now()
    return PostTarget.objects.filter(
        Q(status=TargetStatus.SCHEDULED, scheduled_at__lt=now - LATE_AFTER)
        | Q(status=TargetStatus.UPLOADING, scheduled_at__lt=now - UPLOAD_LATE_AFTER)
        | Q(
            status=TargetStatus.PROCESSING,
            scheduled_at__lt=now - PROCESSING_LATE_AFTER,
        ),
        post__is_draft=False,
    ).order_by("scheduled_at")


def alert_late_targets() -> None:
    """One message for all late targets, again only once the oldest has
    changed or a day has passed, so an outage sends one, not hundreds. Only
    ids and times: no creator content leaves the server this way."""
    late = list(late_targets()[:ALERT_LISTS])
    if not late:
        return
    count = late_targets().count()
    lines = [
        f"- target {target.pk} ({target.platform}, {target.status}) of post "
        f"{target.post_id}, due {target.scheduled_at:%Y-%m-%d %H:%M} UTC"
        for target in late
    ]
    if count > len(late):
        lines.append(f"- and {count - len(late)} more")
    alert_operators(
        f"{count} late post target{'' if count == 1 else 's'}",
        "\n".join(lines),
        once_key=f"late:{late[0].pk}",
    )

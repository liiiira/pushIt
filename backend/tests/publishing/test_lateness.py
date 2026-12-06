import datetime as dt
from typing import Any

import pytest
from django.conf import settings as django_settings
from django.core import mail
from django.utils import timezone

from pushit.posts.choices import TargetStatus
from pushit.publishing.services import late_targets
from pushit.publishing.tasks import alert_late_targets
from tests.posts.factories import PostFactory, TargetFactory

pytestmark = pytest.mark.django_db


def due(minutes_ago: int, **fields: Any):
    return TargetFactory(
        scheduled_at=timezone.now() - dt.timedelta(minutes=minutes_ago), **fields
    )


@pytest.fixture(autouse=True)
def operators(settings: Any) -> None:
    settings.ADMINS = [("Operator", "ops@example.com")]
    settings.EMAIL_BACKEND = "django.core.mail.backends.locmem.EmailBackend"


def test_a_target_not_started_5_minutes_after_its_time_is_late() -> None:
    late = due(6)
    due(4)
    due(30, status=TargetStatus.UPLOADING)
    due(30, status=TargetStatus.AWAITING_USER)
    due(30, post=PostFactory(is_draft=True))

    assert [target.pk for target in late_targets()] == [late.pk]


def test_the_operators_are_told_once_per_late_target() -> None:
    late = due(6)

    alert_late_targets()
    alert_late_targets()

    [message] = mail.outbox
    assert str(late.pk) in message.body
    assert late.post.caption not in message.body


def test_an_outside_monitor_sees_late_posts(client) -> None:
    response = client.get("/api/v1/health/publishing")
    assert (response.status_code, response.json()) == (200, {"late": 0})

    due(6)

    response = client.get("/api/v1/health/publishing")
    assert (response.status_code, response.json()) == (503, {"late": 1})


def test_late_posts_are_looked_for_every_minute() -> None:
    entry = django_settings.CELERY_BEAT_SCHEDULE["publishing-alert-late"]

    assert entry["task"] == "pushit.publishing.tasks.alert_late_targets"
    assert entry["schedule"] == dt.timedelta(minutes=1)

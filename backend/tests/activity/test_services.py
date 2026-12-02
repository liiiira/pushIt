import datetime as dt
import logging
import uuid

import pytest
import time_machine

from pushit.activity.models import ActivityItem, ActivityKind
from pushit.activity.services import notify, record
from pushit.core.choices import Platform
from tests.dart_enums import dart_enum_names
from tests.users.factories import UserFactory

NOW = dt.datetime(2026, 11, 12, 14, 48, tzinfo=dt.UTC)


def test_kinds_match_the_app_enum() -> None:
    assert ActivityKind.values == dart_enum_names("activity_kind.dart")


@pytest.mark.django_db
@time_machine.travel(NOW, tick=False)
def test_record_keeps_what_the_activity_screen_shows() -> None:
    user = UserFactory()
    post_id = uuid.uuid4()

    item = record(
        user,
        ActivityKind.FAILED,
        post_id=post_id,
        post_title="Mic test",
        platform=Platform.TIKTOK,
    )

    stored = ActivityItem.objects.get(id=item.id)
    assert stored.user == user
    assert stored.kind == "failed"
    assert stored.occurred_at == NOW
    assert stored.post_id == post_id
    assert stored.post_title == "Mic test"
    assert stored.platform == "tiktok"
    assert stored.platform_count is None


@pytest.mark.django_db
def test_record_needs_only_a_kind() -> None:
    item = record(UserFactory(), ActivityKind.RECONNECT_NEEDED)

    assert item.post_id is None
    assert item.post_title == ""
    assert item.platform == ""


@pytest.mark.django_db
def test_items_are_deleted_with_their_user() -> None:
    user = UserFactory()
    record(user, ActivityKind.PUBLISHED, platform_count=3)

    user.delete()

    assert ActivityItem.objects.count() == 0


@pytest.mark.django_db
def test_notify_logs_until_push_exists(caplog: pytest.LogCaptureFixture) -> None:
    user = UserFactory()

    with caplog.at_level(logging.INFO, logger="pushit.activity"):
        notify(user, ActivityKind.ASSISTED_REMINDER, platform=Platform.INSTAGRAM)

    assert "assistedReminder" in caplog.text
    assert str(user.id) in caplog.text

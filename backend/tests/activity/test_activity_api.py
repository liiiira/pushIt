import datetime as dt
import uuid
from typing import Any

import pytest
import time_machine
from django.conf import settings
from django.contrib import admin
from rest_framework.test import APIClient

from pushit.activity.choices import ActivityKind, FeedbackKind
from pushit.activity.models import ActivityItem, Feedback
from pushit.activity.services import record
from pushit.activity.tasks import forget_old_activity
from pushit.core.choices import Platform
from tests.contract import assert_shape
from tests.dart_enums import dart_enum_names
from tests.users.factories import UserFactory

NOW = dt.datetime(2026, 12, 3, 9, 0, tzinfo=dt.UTC)

pytestmark = pytest.mark.django_db


@pytest.fixture(autouse=True)
def _frozen():
    with time_machine.travel(NOW, tick=False):
        yield


@pytest.fixture
def user():
    return UserFactory()


@pytest.fixture
def client(user) -> APIClient:
    api = APIClient()
    api.force_authenticate(user)
    return api


def item_at(
    user, when: dt.datetime, kind=ActivityKind.PUBLISHED, **fields
) -> ActivityItem:
    item = record(user, kind, **fields)
    ActivityItem.objects.filter(pk=item.pk).update(occurred_at=when)
    return item


class TestActivity:
    def test_lists_the_last_30_days_newest_first(self, client, user) -> None:
        older = item_at(user, NOW - dt.timedelta(days=3))
        newer = item_at(user, NOW - dt.timedelta(hours=1))
        item_at(user, NOW - dt.timedelta(days=30, minutes=1))
        item_at(UserFactory(), NOW)

        response = client.get("/api/v1/activity")

        assert response.status_code == 200
        assert [item["id"] for item in response.json()] == [
            str(newer.pk),
            str(older.pk),
        ]

    def test_items_have_the_example_shape(self, client, user) -> None:
        post_id = uuid.uuid4()
        item_at(
            user,
            NOW - dt.timedelta(hours=1),
            post_id=post_id,
            post_title="Morning",
            platform_count=3,
        )
        record(user, ActivityKind.RECONNECT_NEEDED, platform=Platform.YOUTUBE)

        body = client.get("/api/v1/activity").json()

        assert_shape(body, "activity_list.json")
        reconnect, published = body
        assert reconnect | {"id": "-", "occurred_at": "-"} == {
            "id": "-",
            "kind": "reconnectNeeded",
            "occurred_at": "-",
            "post_id": None,
            "post_title": None,
            "platform": "youtube",
            "platform_count": None,
        }
        assert published["post_id"] == str(post_id)
        assert published["post_title"] == "Morning"
        assert published["platform"] is None
        assert published["platform_count"] == 3
        assert published["occurred_at"] == "2026-12-03T08:00:00Z"

    def test_needs_a_signed_in_user(self) -> None:
        assert APIClient().get("/api/v1/activity").status_code == 401


class TestCleanup:
    def test_forgets_items_older_than_30_days(self, user) -> None:
        kept = item_at(user, NOW - dt.timedelta(days=29, hours=23))
        item_at(user, NOW - dt.timedelta(days=30, minutes=1))

        forget_old_activity()

        assert list(ActivityItem.objects.values_list("pk", flat=True)) == [kept.pk]

    def test_the_beat_runs_it_every_day(self) -> None:
        entry = settings.CELERY_BEAT_SCHEDULE["activity-forget-old"]

        assert entry["task"] == forget_old_activity.name
        assert entry["schedule"] == dt.timedelta(days=1)


class TestNotificationPreferences:
    def test_defaults_without_a_saved_choice(self, client) -> None:
        response = client.get("/api/v1/settings/notifications")

        assert response.status_code == 200
        assert_shape(response.json(), "settings_notifications.json")
        assert response.json() == {
            "published": True,
            "failed": True,
            "reconnect_reminders": True,
            "assisted": True,
            "weekly_plan": False,
        }

    def test_saves_all_five_for_this_creator(self, client) -> None:
        chosen = {
            "published": False,
            "failed": True,
            "reconnect_reminders": False,
            "assisted": True,
            "weekly_plan": True,
        }

        response = client.put("/api/v1/settings/notifications", chosen, format="json")

        assert response.status_code == 200
        assert response.json() == chosen
        assert client.get("/api/v1/settings/notifications").json() == chosen
        other = APIClient()
        other.force_authenticate(UserFactory())
        assert other.get("/api/v1/settings/notifications").json()["published"] is True

    def test_a_missing_preference_is_invalid(self, client) -> None:
        response = client.put(
            "/api/v1/settings/notifications",
            {"published": False, "failed": True},
            format="json",
        )

        assert response.status_code == 400
        assert response.json()["error"]["code"] == "validation"
        assert set(response.json()["error"]["fields"]) == {
            "reconnect_reminders",
            "assisted",
            "weekly_plan",
        }


class TestFeedback:
    def send(self, client: APIClient, **body: Any):
        payload = {
            "kind": "idea",
            "message": "Dark mode for the calendar",
            "device_details": None,
        }
        return client.post("/api/v1/feedback", payload | body, format="json")

    def test_kinds_match_the_app_enum(self) -> None:
        assert FeedbackKind.values == dart_enum_names("feedback_kind.dart")

    def test_is_stored_for_the_team(self, client, user) -> None:
        response = self.send(
            client,
            kind="problem",
            message="  The calendar is slow  ",
            device_details="pushIt 0.1.0 · android 14 · fr_DZ",
        )

        assert response.status_code == 204
        feedback = Feedback.objects.get()
        assert (feedback.user, feedback.kind, feedback.message) == (
            user,
            "problem",
            "The calendar is slow",
        )
        assert feedback.device_details == "pushIt 0.1.0 · android 14 · fr_DZ"

    def test_without_device_details(self, client) -> None:
        assert self.send(client).status_code == 204
        assert Feedback.objects.get().device_details == ""

    @pytest.mark.parametrize(
        ("body", "field", "code"),
        [
            ({"message": "   "}, "message", "required"),
            ({"message": "x" * 5001}, "message", "too_long"),
            ({"kind": "complaint"}, "kind", "unknown"),
            ({"device_details": "x" * 501}, "device_details", "too_long"),
        ],
    )
    def test_invalid_feedback(self, client, body, field, code) -> None:
        response = self.send(client, **body)

        assert response.status_code == 400
        assert response.json()["error"]["fields"][field] == [code]
        assert not Feedback.objects.exists()

    def test_ten_an_hour(self, client) -> None:
        for _ in range(10):
            assert self.send(client).status_code == 204

        response = self.send(client)

        assert response.status_code == 429
        assert response.json()["error"]["code"] == "throttled"

    def test_is_read_only_in_the_admin(self, rf) -> None:
        feedback_admin = admin.site._registry[Feedback]
        request = rf.get("/admin/")
        request.user = UserFactory(is_staff=True, is_superuser=True)

        assert not feedback_admin.has_add_permission(request)
        assert not feedback_admin.has_change_permission(request)

import logging
import uuid
from typing import Any

import pytest
from rest_framework.test import APIClient

from pushit.activity.choices import ActivityKind
from pushit.activity.models import Device, NotificationPreferences
from pushit.activity.push import LogSender
from pushit.activity.services import notify, record_and_notify
from pushit.core.choices import Platform
from tests.activity.recording_sender import RecordingSender
from tests.users.factories import UserFactory

pytestmark = pytest.mark.django_db

TOKEN = "fcm-token-of-this-phone"


@pytest.fixture(autouse=True)
def sent(settings: Any) -> list:
    settings.PUSH_SENDER = "tests.activity.recording_sender.RecordingSender"
    RecordingSender.sent.clear()
    return RecordingSender.sent


@pytest.fixture
def user():
    return UserFactory()


def signed_in(user) -> APIClient:
    api = APIClient()
    api.force_authenticate(user)
    return api


def register(user, token: str = TOKEN):
    return signed_in(user).post("/api/v1/devices", {"fcm_token": token}, format="json")


class TestDevices:
    def test_registers_this_device(self, user) -> None:
        assert register(user).status_code == 204
        assert register(user).status_code == 204

        assert list(Device.objects.values_list("user", "fcm_token")) == [
            (user.pk, TOKEN)
        ]

    def test_a_token_moves_to_whoever_registers_it_last(self, user) -> None:
        register(user)
        next_owner = UserFactory()

        assert register(next_owner).status_code == 204

        assert list(Device.objects.values_list("user", flat=True)) == [next_owner.pk]

    def test_an_empty_token_is_invalid(self, user) -> None:
        response = register(user, token="")

        assert response.status_code == 400
        assert list(response.json()["error"]["fields"]) == ["fcm_token"]

    def test_needs_a_signed_in_user(self) -> None:
        response = APIClient().post(
            "/api/v1/devices", {"fcm_token": TOKEN}, format="json"
        )

        assert response.status_code == 401


class TestSignOut:
    def tokens(self, user) -> dict:
        user.set_password("correct horse")
        user.save()
        return (
            APIClient()
            .post(
                "/api/v1/auth/token",
                {"email": user.email, "password": "correct horse"},
                format="json",
            )
            .json()
        )

    def sign_out(self, refresh: str, token: str = TOKEN) -> int:
        return (
            APIClient()
            .post(
                "/api/v1/auth/sign-out",
                {"refresh": refresh, "fcm_token": token},
                format="json",
            )
            .status_code
        )

    def test_signing_out_removes_this_device(self, user) -> None:
        register(user)
        register(user, token="other-phone")

        assert self.sign_out(self.tokens(user)["refresh"]) == 204

        assert list(Device.objects.values_list("fcm_token", flat=True)) == [
            "other-phone"
        ]

    def test_only_the_refresh_tokens_owner_loses_the_device(self, user) -> None:
        register(user)
        someone = UserFactory()

        assert self.sign_out(self.tokens(someone)["refresh"]) == 204
        assert self.sign_out("not-a-token") == 204

        assert Device.objects.filter(user=user).exists()


class TestNotify:
    def test_sends_the_item_to_each_device(self, user, sent) -> None:
        register(user)
        register(user, token="tablet")
        post_id = uuid.uuid4()

        notify(
            user,
            ActivityKind.PUBLISHED,
            post_id=post_id,
            post_title="Morning",
            platform_count=3,
        )

        data = {
            "kind": "published",
            "post_id": str(post_id),
            "post_title": "Morning",
            "platform_count": "3",
        }
        assert sorted(sent) == [("fcm-token-of-this-phone", data), ("tablet", data)]

    def test_without_a_device_nothing_is_sent(self, user, sent) -> None:
        notify(user, ActivityKind.FAILED, platform=Platform.TIKTOK)

        assert sent == []

    @pytest.mark.parametrize(
        ("kind", "preference"),
        [
            (ActivityKind.PUBLISHED, "published"),
            (ActivityKind.FAILED, "failed"),
            (ActivityKind.RECONNECT_NEEDED, "reconnect_reminders"),
            (ActivityKind.ASSISTED_REMINDER, "assisted"),
            (ActivityKind.ASSISTED_CONFIRMED, "assisted"),
        ],
    )
    def test_each_kind_follows_its_preference(
        self, user, sent, kind, preference
    ) -> None:
        register(user)
        NotificationPreferences.objects.create(user=user, **{preference: False})

        notify(user, kind, platform=Platform.YOUTUBE)
        assert sent == []

        NotificationPreferences.objects.filter(user=user).update(**{preference: True})
        notify(user, kind, platform=Platform.YOUTUBE)
        assert [data["kind"] for _, data in sent] == [kind.value]

    def test_the_weekly_plan_switch_blocks_no_activity_push(self, user, sent) -> None:
        register(user)
        NotificationPreferences.objects.create(user=user, weekly_plan=False)

        notify(user, ActivityKind.RECONNECT_NEEDED, platform=Platform.YOUTUBE)

        assert sent == [(TOKEN, {"kind": "reconnectNeeded", "platform": "youtube"})]


def test_the_dev_sender_logs_the_push_but_not_the_token(caplog) -> None:
    with caplog.at_level(logging.INFO, logger="pushit.activity"):
        LogSender().send(TOKEN, {"kind": "published", "post_title": "Morning"})

    assert "published" in caplog.text
    assert TOKEN not in caplog.text


class TestRecordAndNotify:
    def test_records_now_and_pushes_once_committed(
        self, user, sent, django_capture_on_commit_callbacks
    ) -> None:
        register(user)

        with django_capture_on_commit_callbacks() as on_commit:
            item = record_and_notify(
                user, ActivityKind.FAILED, post_title="Morning", platform="tiktok"
            )
            assert sent == []
        for callback in on_commit:
            callback()

        assert (item.kind, item.post_title, item.platform) == (
            ActivityKind.FAILED,
            "Morning",
            "tiktok",
        )
        data = {"kind": "failed", "post_title": "Morning", "platform": "tiktok"}
        assert sent == [(TOKEN, data)]

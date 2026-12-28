import datetime as dt
import uuid
from typing import Any

import pytest
from django.conf import settings

from pushit.accounts.choices import AccountHealth
from pushit.accounts.models import ConnectedAccount
from pushit.accounts.renewal import (
    RENEW_AHEAD,
    check_refused_sign_in,
    fresh_credentials_for,
)
from pushit.accounts.services import credentials_for, health_of
from pushit.accounts.tasks import keep_sign_ins_fresh
from pushit.activity.choices import ActivityKind
from pushit.activity.models import ActivityItem
from pushit.activity.services import register_device
from pushit.core.choices import AccountMode, Platform
from pushit.core.errors import ValidationFailed
from pushit.platforms.adapter import Credentials, PlatformError, PublishRequest
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.sandbox import SandboxAdapter
from tests.activity.recording_sender import RecordingSender
from tests.users.factories import UserFactory

NOW = dt.datetime(2026, 11, 12, 14, 48, tzinfo=dt.UTC)
# Due for renewal, but the app does not show it expiring yet (7 days).
DUE = NOW + dt.timedelta(days=7, hours=12)
SOON = NOW + dt.timedelta(days=3)

PUBLISHING = PublishRequest(
    reference="r1", video_url="https://storage.example.com/v.mp4", caption="Hi"
)

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("frozen")]


@pytest.fixture
def renewals(monkeypatch: pytest.MonkeyPatch) -> list[str | None]:
    """The refresh tokens the platforms were asked to renew."""
    calls: list[str | None] = []
    renew = SandboxAdapter.refresh

    def spy(adapter: SandboxAdapter, credentials: Credentials) -> Credentials:
        calls.append(credentials.refresh_token)
        return renew(adapter, credentials)

    monkeypatch.setattr(SandboxAdapter, "refresh", spy)
    return calls


def account(**fields) -> ConnectedAccount:
    defaults = {
        "platform": Platform.YOUTUBE,
        "mode": AccountMode.AUTOMATIC,
        "access_token": "ya29.access",
        "refresh_token": "1//refresh",
        "sign_in_expires_at": NOW + dt.timedelta(days=60),
    }
    user = fields.pop("user", None) or UserFactory()
    return ConnectedAccount.objects.create(user=user, **defaults | fields)


def assisted(**fields) -> ConnectedAccount:
    return account(
        mode=AccountMode.ASSISTED,
        access_token=None,
        refresh_token=None,
        sign_in_expires_at=None,
        **fields,
    )


def run() -> None:
    """One run of the beat task."""
    keep_sign_ins_fresh()


class TestRenewal:
    def test_renews_a_sign_in_before_the_app_shows_it_expiring(self, renewals) -> None:
        due = account(sign_in_expires_at=DUE)

        run()

        due.refresh_from_db()
        assert renewals == ["1//refresh"]
        assert due.access_token.startswith("sandbox-access-")
        assert due.sign_in_expires_at > NOW + RENEW_AHEAD
        assert not ActivityItem.objects.exists()

    def test_the_renewed_account_publishes_and_the_old_sign_in_does_not(
        self,
    ) -> None:
        due = account(sign_in_expires_at=DUE)
        before = credentials_for(due)
        youtube = SandboxAdapter(Platform.YOUTUBE)

        run()

        due.refresh_from_db()
        assert youtube.publish(credentials_for(due), PUBLISHING).post_id
        with pytest.raises(PlatformError) as refused:
            youtube.publish(before, PUBLISHING)
        assert refused.value.reason == TargetFailureReason.SIGN_IN_EXPIRED

    def test_leaves_alone_what_is_not_due_or_cannot_be_renewed(self, renewals) -> None:
        later = NOW + dt.timedelta(days=30)
        account(sign_in_expires_at=later)
        account(platform=Platform.LINKEDIN, sign_in_expires_at=None)
        account(platform=Platform.BLUESKY, refresh_token=None, sign_in_expires_at=later)
        assisted(platform=Platform.INSTAGRAM)

        run()

        assert renewals == []

    def test_a_second_run_does_not_renew_again(self, renewals) -> None:
        account(sign_in_expires_at=DUE)

        run()
        run()

        assert len(renewals) == 1

    def test_keeps_the_refresh_token_when_the_platform_sends_none(
        self, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        renewed = Credentials(
            access_token="new-access",
            refresh_token=None,
            expires_at=NOW + dt.timedelta(days=60),
        )
        monkeypatch.setattr(SandboxAdapter, "refresh", lambda _a, _c: renewed)
        due = account(sign_in_expires_at=DUE)

        run()

        due.refresh_from_db()
        assert (due.access_token, due.refresh_token) == ("new-access", "1//refresh")

    def test_an_outage_waits_for_the_next_run(
        self, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setenv("PUSHIT_SANDBOX_FAILURES", "youtube:refresh:network")
        due = account(sign_in_expires_at=DUE)

        run()

        due.refresh_from_db()
        assert (due.access_token, due.refresh_token, due.sign_in_expires_at) == (
            "ya29.access",
            "1//refresh",
            DUE,
        )
        assert not ActivityItem.objects.exists()

    @pytest.mark.parametrize("reason", ["signInExpired", "rejectedByPlatform"])
    def test_a_refused_renewal_ends_the_sign_in_and_reminds(
        self, monkeypatch: pytest.MonkeyPatch, reason: str
    ) -> None:
        monkeypatch.setenv("PUSHIT_SANDBOX_FAILURES", f"youtube:refresh:{reason}")
        due = account(sign_in_expires_at=DUE)

        run()

        due.refresh_from_db()
        assert due.refresh_token is None
        assert health_of(due) == AccountHealth.EXPIRED
        assert ActivityItem.objects.get().kind == ActivityKind.RECONNECT_NEEDED


class TestFreshCredentials:
    """What publishing signs in with (B's slice)."""

    def test_renews_first_when_due(self, renewals) -> None:
        due = account(sign_in_expires_at=DUE)

        credentials = fresh_credentials_for(due.id)

        assert renewals == ["1//refresh"]
        assert credentials.access_token.startswith("sandbox-access-")

    def test_otherwise_the_stored_ones(self, renewals) -> None:
        later = account()

        assert fresh_credentials_for(later.id).access_token == "ya29.access"
        assert renewals == []

    @pytest.mark.parametrize(
        ("left", "renewed"),
        [
            (dt.timedelta(minutes=-5), True),
            (dt.timedelta(minutes=14), True),
            (dt.timedelta(minutes=16), False),
        ],
    )
    def test_renews_first_an_access_token_that_ends_before_the_sign_in(
        self, renewals, left: dt.timedelta, renewed: bool
    ) -> None:
        """Bluesky's lasts 2 hours and its sign-in 90 days; a call takes
        minutes at most."""
        later = account(access_expires_at=NOW + left)

        fresh_credentials_for(later.id)

        assert renewals == (["1//refresh"] if renewed else [])

    def test_keeps_the_renewed_access_token_s_end(
        self, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        ends = NOW + dt.timedelta(hours=2)
        monkeypatch.setattr(
            SandboxAdapter,
            "refresh",
            lambda *_: Credentials("new", "new-refresh", DUE, access_expires_at=ends),
        )
        later = account(access_expires_at=NOW)

        credentials = fresh_credentials_for(later.id)

        later.refresh_from_db()
        assert later.access_expires_at == credentials.access_expires_at == ends
        assert fresh_credentials_for(later.id) == credentials, "renewed once"

    def test_the_beat_leaves_access_tokens_to_publishing(self, renewals) -> None:
        account(access_expires_at=NOW)

        run()

        assert renewals == []

    def test_an_assisted_account_has_none(self) -> None:
        with pytest.raises(ValidationFailed):
            fresh_credentials_for(assisted().id)


class TestRefusedSignIn:
    """A platform refused a call as signed out, long before the sign-in's
    known end, or with no known end at all."""

    def test_a_stale_access_token_is_renewed(self, renewals) -> None:
        refused = account()

        assert check_refused_sign_in(refused.id, credentials_for(refused)) is True

        assert renewals == ["1//refresh"]
        refused.refresh_from_db()
        assert refused.access_token.startswith("sandbox-access-")
        assert health_of(refused) == AccountHealth.CONNECTED

    def test_the_renewed_access_token_keeps_its_own_end(
        self, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        """With the old end, the next call would renew it once more."""
        ends = NOW + dt.timedelta(hours=2)
        monkeypatch.setattr(
            SandboxAdapter,
            "refresh",
            lambda *_: Credentials("new", "new-refresh", DUE, access_expires_at=ends),
        )
        refused = account(access_expires_at=NOW + dt.timedelta(hours=1))

        assert check_refused_sign_in(refused.id, credentials_for(refused)) is True

        refused.refresh_from_db()
        assert refused.access_expires_at == ends

    @pytest.mark.parametrize("ends", [None, NOW + dt.timedelta(days=60)])
    def test_one_the_platform_will_not_renew_ends_and_reminds_once(
        self, monkeypatch: pytest.MonkeyPatch, ends: dt.datetime | None
    ) -> None:
        monkeypatch.setenv("PUSHIT_SANDBOX_FAILURES", "youtube:refresh:signInExpired")
        refused = account(sign_in_expires_at=ends)

        for _ in range(2):
            assert check_refused_sign_in(refused.id, credentials_for(refused)) is False
            refused.refresh_from_db()
            run()

        assert (refused.refresh_token, refused.sign_in_expires_at) == (None, NOW)
        assert health_of(refused) == AccountHealth.EXPIRED
        assert ActivityItem.objects.get().kind == ActivityKind.RECONNECT_NEEDED

    def test_one_with_nothing_to_renew_with_ends_at_once(self, renewals) -> None:
        refused = account(platform=Platform.INSTAGRAM, refresh_token=None)

        assert check_refused_sign_in(refused.id, credentials_for(refused)) is False

        assert renewals == []
        refused.refresh_from_db()
        assert health_of(refused) == AccountHealth.EXPIRED

    def test_one_that_had_ended_keeps_its_end(self) -> None:
        ended = NOW - dt.timedelta(days=1)
        refused = account(refresh_token=None, sign_in_expires_at=ended)

        assert check_refused_sign_in(refused.id, credentials_for(refused)) is False

        refused.refresh_from_db()
        assert refused.sign_in_expires_at == ended

    def test_an_outage_ends_nothing(self, monkeypatch: pytest.MonkeyPatch) -> None:
        monkeypatch.setenv("PUSHIT_SANDBOX_FAILURES", "youtube:refresh:network")
        refused = account(sign_in_expires_at=None)

        assert check_refused_sign_in(refused.id, credentials_for(refused)) is True

        refused.refresh_from_db()
        assert (refused.refresh_token, refused.sign_in_expires_at) == (
            "1//refresh",
            None,
        )

    def test_a_sign_in_made_since_is_left_alone(self, renewals) -> None:
        """The creator reconnected while the call with the old one ran."""
        reconnected = account(platform=Platform.INSTAGRAM, refresh_token=None)
        old = Credentials(access_token="old", refresh_token=None, expires_at=None)

        assert check_refused_sign_in(reconnected.id, old) is True

        assert renewals == []
        reconnected.refresh_from_db()
        assert health_of(reconnected) == AccountHealth.CONNECTED

    def test_an_account_assisted_or_gone_since_has_no_sign_in(self) -> None:
        old = Credentials(access_token="old", refresh_token=None, expires_at=None)
        since = assisted()

        assert check_refused_sign_in(since.id, old) is False
        assert check_refused_sign_in(uuid.uuid4(), old) is False

        since.refresh_from_db()
        assert since.sign_in_expires_at is None


class TestReminders:
    def test_reminds_once_about_a_sign_in_that_cannot_be_renewed(
        self, settings: Any, django_capture_on_commit_callbacks
    ) -> None:
        settings.PUSH_SENDER = "tests.activity.recording_sender.RecordingSender"
        RecordingSender.sent.clear()
        soon = account(refresh_token=None, sign_in_expires_at=SOON)
        register_device(soon.user, "phone")

        with django_capture_on_commit_callbacks(execute=True):
            run()
            run()

        item = ActivityItem.objects.get()
        assert (item.user, item.kind, item.platform) == (
            soon.user,
            ActivityKind.RECONNECT_NEEDED,
            Platform.YOUTUBE,
        )
        assert RecordingSender.sent == [
            ("phone", {"kind": "reconnectNeeded", "platform": "youtube"})
        ]

    def test_an_expired_sign_in_is_reminded(self) -> None:
        account(refresh_token=None, sign_in_expires_at=NOW - dt.timedelta(days=1))

        run()

        assert ActivityItem.objects.count() == 1

    def test_a_new_sign_in_rearms_the_reminder(self) -> None:
        soon = account(refresh_token=None, sign_in_expires_at=SOON)
        run()
        # Reconnected since, and that sign-in ends soon too.
        soon.sign_in_expires_at = NOW + dt.timedelta(days=2)
        soon.save()

        run()

        assert ActivityItem.objects.count() == 2

    def test_connected_and_assisted_accounts_are_not_reminded(self) -> None:
        account()
        assisted(platform=Platform.TIKTOK)

        run()

        assert not ActivityItem.objects.exists()


def test_the_beat_runs_it_every_hour() -> None:
    entry = settings.CELERY_BEAT_SCHEDULE["accounts-keep-sign-ins-fresh"]

    assert entry["task"] == keep_sign_ins_fresh.name
    assert entry["schedule"] == dt.timedelta(hours=1)

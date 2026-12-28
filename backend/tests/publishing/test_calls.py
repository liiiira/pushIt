"""What follows a platform's refusal, and the credentials every call needs."""

import datetime as dt

import pytest
from django.utils import timezone

from pushit.accounts.choices import AccountHealth
from pushit.accounts.services import health_of
from pushit.core.choices import AccountMode
from pushit.platforms.adapter import PlatformError
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.sandbox import FAILURES_VARIABLE
from pushit.posts.models import PostTarget
from pushit.publishing.calls import (
    MAX_ATTEMPTS,
    Retry,
    after_refusal,
    credentials_of,
)
from tests.posts.factories import AccountFactory, TargetFactory

NETWORK = PlatformError(TargetFailureReason.NETWORK)
SIGNED_OUT = PlatformError(TargetFailureReason.SIGN_IN_EXPIRED)
A_MINUTE = Retry(after=dt.timedelta(minutes=1))


def on_a_renewable_account() -> PostTarget:
    account = AccountFactory(refresh_token="refresh")
    return TargetFactory(post__user=account.user, account=account)


def refused(target: PostTarget, error: PlatformError, attempts: int) -> Retry | None:
    """What follows when the platform answers the target's call with error."""
    credentials = credentials_of(target)
    assert credentials is not None
    return after_refusal(target, credentials, error, attempts)


@pytest.mark.django_db
class TestAfterRefusal:
    @pytest.mark.parametrize("attempts", range(1, MAX_ATTEMPTS))
    def test_a_network_error_is_tried_again_a_minute_later_per_attempt(
        self, attempts: int
    ) -> None:
        assert refused(TargetFactory(), NETWORK, attempts) == Retry(
            after=dt.timedelta(minutes=attempts)
        )

    @pytest.mark.parametrize("error", [NETWORK, SIGNED_OUT], ids=lambda e: e.reason)
    def test_past_the_last_attempt_it_is_final(self, error: PlatformError) -> None:
        target = on_a_renewable_account()

        assert refused(target, error, MAX_ATTEMPTS) is None

    @pytest.mark.parametrize(
        "reason",
        [
            reason
            for reason in TargetFailureReason
            if reason
            not in (TargetFailureReason.NETWORK, TargetFailureReason.SIGN_IN_EXPIRED)
        ],
    )
    def test_any_other_error_is_final_at_once(
        self, reason: TargetFailureReason
    ) -> None:
        target = TargetFactory()

        assert refused(target, PlatformError(reason), 1) is None

        target.account.refresh_from_db()
        assert health_of(target.account) == AccountHealth.CONNECTED

    def test_a_sign_in_that_renews_is_tried_again_in_a_minute(self) -> None:
        target = on_a_renewable_account()

        assert refused(target, SIGNED_OUT, MAX_ATTEMPTS - 1) == A_MINUTE

    @pytest.mark.parametrize("attempts", [1, MAX_ATTEMPTS])
    def test_one_that_does_not_renew_is_final_and_ends(
        self, monkeypatch: pytest.MonkeyPatch, attempts: int
    ) -> None:
        monkeypatch.setenv(FAILURES_VARIABLE, "youtube:refresh:signInExpired")
        target = on_a_renewable_account()

        assert refused(target, SIGNED_OUT, attempts) is None

        target.account.refresh_from_db()
        assert health_of(target.account) == AccountHealth.EXPIRED


@pytest.mark.django_db
class TestCredentialsOf:
    def test_a_live_sign_in_gives_its_tokens(self) -> None:
        credentials = credentials_of(TargetFactory())

        assert credentials is not None
        assert credentials.access_token == "access"

    def test_no_account_gives_none(self) -> None:
        assert credentials_of(TargetFactory(account=None)) is None

    def test_an_assisted_account_gives_none(self) -> None:
        account = AccountFactory(mode=AccountMode.ASSISTED, access_token=None)

        assert credentials_of(TargetFactory(account=account)) is None

    def test_a_sign_in_that_ended_and_cannot_be_renewed_gives_none(self) -> None:
        ended = timezone.now() - dt.timedelta(minutes=1)
        account = AccountFactory(sign_in_expires_at=ended, refresh_token=None)

        assert credentials_of(TargetFactory(account=account)) is None

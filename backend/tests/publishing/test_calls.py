"""The retry policy every platform call follows (publish and delete)."""

import datetime as dt

import pytest
from django.utils import timezone

from pushit.core.choices import AccountMode
from pushit.platforms.adapter import PlatformError
from pushit.platforms.choices import TargetFailureReason
from pushit.publishing.calls import (
    MAX_ATTEMPTS,
    Retry,
    credentials_of,
    retry_on_network,
)
from tests.posts.factories import AccountFactory, TargetFactory

NETWORK = PlatformError(TargetFailureReason.NETWORK)


@pytest.mark.parametrize("attempts", range(1, MAX_ATTEMPTS))
def test_a_network_error_is_tried_again_a_minute_later_per_attempt(
    attempts: int,
) -> None:
    assert retry_on_network(NETWORK, attempts) == Retry(
        after=dt.timedelta(minutes=attempts)
    )


def test_past_the_last_attempt_it_is_final() -> None:
    assert retry_on_network(NETWORK, MAX_ATTEMPTS) is None


@pytest.mark.parametrize(
    "reason",
    [reason for reason in TargetFailureReason if reason != TargetFailureReason.NETWORK],
)
def test_any_other_error_is_final_at_once(reason: TargetFailureReason) -> None:
    assert retry_on_network(PlatformError(reason), 1) is None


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

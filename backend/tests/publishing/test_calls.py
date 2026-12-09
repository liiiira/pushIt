"""The retry policy every platform call follows (publish and delete)."""

import datetime as dt

import pytest

from pushit.platforms.adapter import PlatformError
from pushit.platforms.choices import TargetFailureReason
from pushit.publishing.calls import MAX_ATTEMPTS, Retry, retry_on_network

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

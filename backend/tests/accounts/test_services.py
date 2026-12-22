import datetime as dt

import pytest
import time_machine

from pushit.accounts.choices import AccountHealth
from pushit.accounts.models import ConnectedAccount
from pushit.accounts.services import (
    EXPIRING_SOON_WITHIN,
    credentials_for,
    health_of,
)
from pushit.core.choices import AccountMode, Platform
from pushit.core.errors import ValidationFailed
from tests.dart_enums import dart_enum_names
from tests.users.factories import UserFactory

NOW = dt.datetime(2026, 11, 12, 14, 48, tzinfo=dt.UTC)


def account(**fields) -> ConnectedAccount:
    defaults = {
        "platform": Platform.YOUTUBE,
        "mode": AccountMode.AUTOMATIC,
        "access_token": "ya29.access",
        "refresh_token": "1//refresh",
        "sign_in_expires_at": NOW + dt.timedelta(days=60),
    }
    return ConnectedAccount.objects.create(user=UserFactory(), **defaults | fields)


def test_health_matches_the_app_enum() -> None:
    assert AccountHealth.values == dart_enum_names("account_health.dart")


@pytest.mark.django_db
def test_credentials_of_an_automatic_account() -> None:
    credentials = credentials_for(account())

    assert credentials.access_token == "ya29.access"
    assert credentials.refresh_token == "1//refresh"
    assert credentials.expires_at == NOW + dt.timedelta(days=60)
    assert credentials.access_expires_at is None


@pytest.mark.django_db
def test_credentials_carry_when_the_access_token_ends() -> None:
    ends = NOW + dt.timedelta(hours=2)

    assert credentials_for(account(access_expires_at=ends)).access_expires_at == ends


@pytest.mark.django_db
def test_an_assisted_account_has_no_credentials() -> None:
    assisted = account(mode=AccountMode.ASSISTED, access_token=None)

    with pytest.raises(ValidationFailed) as refused:
        credentials_for(assisted)

    assert refused.value.fields == {"account": ["no_sign_in"]}


@pytest.mark.django_db
@time_machine.travel(NOW, tick=False)
@pytest.mark.parametrize(
    ("expires_in", "health"),
    [
        (None, AccountHealth.CONNECTED),
        (dt.timedelta(days=60), AccountHealth.CONNECTED),
        (EXPIRING_SOON_WITHIN + dt.timedelta(seconds=1), AccountHealth.CONNECTED),
        (EXPIRING_SOON_WITHIN, AccountHealth.EXPIRING_SOON),
        (dt.timedelta(hours=1), AccountHealth.EXPIRING_SOON),
        (dt.timedelta(0), AccountHealth.EXPIRED),
        (-dt.timedelta(days=3), AccountHealth.EXPIRED),
    ],
)
def test_health_follows_the_sign_in_expiry(
    expires_in: dt.timedelta | None, health: AccountHealth
) -> None:
    expires_at = None if expires_in is None else NOW + expires_in

    assert health_of(account(sign_in_expires_at=expires_at)) == health


def test_expiring_soon_means_within_seven_days() -> None:
    assert dt.timedelta(days=7) == EXPIRING_SOON_WITHIN

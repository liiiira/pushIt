import pytest
from django.db import IntegrityError, connection

from pushit.accounts.models import ConnectedAccount
from pushit.core.choices import AccountMode, Platform
from tests.users.factories import UserFactory


def make_account(user, platform: str = Platform.YOUTUBE) -> ConnectedAccount:
    return ConnectedAccount.objects.create(
        user=user,
        platform=platform,
        handle="Lyes makes",
        label="Lyes makes",
        account_type="channel",
        mode=AccountMode.AUTOMATIC,
        access_token="ya29.access",
        refresh_token="1//refresh",
    )


@pytest.mark.django_db
def test_tokens_are_encrypted_in_the_database() -> None:
    account = make_account(UserFactory())

    with connection.cursor() as cursor:
        cursor.execute(
            "SELECT access_token, refresh_token FROM accounts_connectedaccount"
            " WHERE id = %s",
            [account.id],
        )
        access, refresh = cursor.fetchone()

    assert "ya29" not in access
    assert "refresh" not in refresh
    reloaded = ConnectedAccount.objects.get(id=account.id)
    assert reloaded.access_token == "ya29.access"
    assert reloaded.refresh_token == "1//refresh"


@pytest.mark.django_db
def test_one_account_per_platform_per_user() -> None:
    user = UserFactory()
    make_account(user)

    with pytest.raises(IntegrityError):
        make_account(user)


@pytest.mark.django_db
def test_two_users_may_connect_the_same_platform() -> None:
    make_account(UserFactory())
    make_account(UserFactory())

    assert ConnectedAccount.objects.count() == 2


@pytest.mark.django_db
def test_deleting_the_user_deletes_their_accounts() -> None:
    user = UserFactory()
    make_account(user)

    user.delete()

    assert ConnectedAccount.objects.count() == 0


@pytest.mark.django_db
def test_an_assisted_account_needs_no_handle_or_tokens() -> None:
    account = ConnectedAccount.objects.create(
        user=UserFactory(), platform=Platform.TIKTOK, mode=AccountMode.ASSISTED
    )

    assert account.handle == ""
    assert account.access_token is None
    assert account.sign_in_expires_at is None

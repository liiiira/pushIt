"""BaseModel: every model's id and timestamps."""

import datetime as dt

import pytest
import time_machine

from pushit.accounts.models import ConnectedAccount
from tests.posts.factories import AccountFactory

pytestmark = pytest.mark.django_db

CREATED = dt.datetime(2026, 11, 12, 15, 48, tzinfo=dt.UTC)
CHANGED = CREATED + dt.timedelta(hours=1)


@pytest.fixture
def account() -> ConnectedAccount:
    with time_machine.travel(CREATED, tick=False):
        return AccountFactory()


def updated_at(account: ConnectedAccount) -> dt.datetime:
    return ConnectedAccount.objects.get(pk=account.pk).updated_at


@pytest.mark.parametrize(
    "fields",
    [["handle"], ("handle",), {"handle"}],
    ids=["list", "tuple", "set"],
)
def test_a_partial_save_moves_updated_at_too(account: ConnectedAccount, fields) -> None:
    account.handle = "@renamed"

    with time_machine.travel(CHANGED, tick=False):
        account.save(update_fields=fields)

    saved = ConnectedAccount.objects.get(pk=account.pk)
    assert (saved.handle, saved.updated_at) == ("@renamed", CHANGED)


def test_an_empty_partial_save_still_saves_nothing(account: ConnectedAccount) -> None:
    with time_machine.travel(CHANGED, tick=False):
        account.save(update_fields=[])

    assert updated_at(account) == CREATED


def test_a_full_save_moves_updated_at(account: ConnectedAccount) -> None:
    with time_machine.travel(CHANGED, tick=False):
        account.save()

    assert updated_at(account) == CHANGED

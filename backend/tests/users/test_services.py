"""Rules the users services keep whoever calls them."""

import pytest

from pushit.core.errors import ValidationFailed
from pushit.users.services import MIN_PASSWORD_LENGTH, set_new_password
from tests.users.factories import UserFactory

pytestmark = pytest.mark.django_db


def test_a_new_password_too_short_is_refused_and_the_old_one_kept() -> None:
    user = UserFactory(password="correct horse")

    with pytest.raises(ValidationFailed) as refused:
        set_new_password(user, "x" * (MIN_PASSWORD_LENGTH - 1))

    assert refused.value.fields == {"password": ["too_short"]}
    user.refresh_from_db()
    assert user.check_password("correct horse")


def test_a_new_password_long_enough_is_set() -> None:
    user = UserFactory()

    set_new_password(user, "x" * MIN_PASSWORD_LENGTH)

    user.refresh_from_db()
    assert user.check_password("x" * MIN_PASSWORD_LENGTH)

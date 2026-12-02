import uuid

import pytest
from django.contrib.auth import get_user_model
from django.db import IntegrityError

User = get_user_model()


@pytest.mark.django_db
def test_users_sign_in_by_email_with_a_uuid_id() -> None:
    user = User.objects.create_user(
        email="Lyes@Example.COM", name="Lyes B.", password="correct horse"
    )

    assert isinstance(user.id, uuid.UUID)
    assert user.email == "Lyes@example.com"
    assert user.check_password("correct horse")
    assert user.is_email_verified is False
    assert user.time_zone == "UTC"
    assert User.USERNAME_FIELD == "email"


@pytest.mark.django_db
def test_an_email_belongs_to_one_user_whatever_its_case() -> None:
    User.objects.create_user(email="lyes@example.com", name="A", password="x" * 8)

    with pytest.raises(IntegrityError):
        User.objects.create_user(email="LYES@example.com", name="B", password="x" * 8)


@pytest.mark.django_db
def test_create_user_requires_an_email() -> None:
    with pytest.raises(ValueError, match="email"):
        User.objects.create_user(email="", name="A", password="x" * 8)


@pytest.mark.django_db
def test_superusers_are_staff() -> None:
    admin = User.objects.create_superuser(
        email="admin@example.com", name="Admin", password="x" * 8
    )

    assert admin.is_staff
    assert admin.is_superuser

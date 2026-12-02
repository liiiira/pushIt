from typing import Any

import pytest
from cryptography.fernet import Fernet
from django.core.exceptions import ImproperlyConfigured
from django.db import connection

from pushit.core.fields import EncryptedTextField

OLD_KEY = Fernet.generate_key().decode()
NEW_KEY = Fernet.generate_key().decode()


def stored(field: EncryptedTextField, value: str | None) -> str | None:
    return field.get_prep_value(value)


def loaded(field: EncryptedTextField, value: str | None) -> str | None:
    return field.from_db_value(value, None, connection)


def test_stores_ciphertext_and_reads_back_the_text() -> None:
    field = EncryptedTextField()

    ciphertext = stored(field, "ya29.secret-token")

    assert ciphertext != "ya29.secret-token"
    assert "secret" not in ciphertext
    assert loaded(field, ciphertext) == "ya29.secret-token"


def test_none_stays_none() -> None:
    field = EncryptedTextField()

    assert stored(field, None) is None
    assert loaded(field, None) is None


def test_values_written_with_an_old_key_still_read_after_rotation(
    settings: Any,
) -> None:
    field = EncryptedTextField()
    settings.FIELD_ENCRYPTION_KEYS = [OLD_KEY]
    ciphertext = stored(field, "refresh-token")

    settings.FIELD_ENCRYPTION_KEYS = [NEW_KEY, OLD_KEY]

    assert loaded(field, ciphertext) == "refresh-token"
    assert Fernet(NEW_KEY.encode()).decrypt(stored(field, "x").encode()) == b"x"


def test_refuses_to_work_without_keys(settings: Any) -> None:
    settings.FIELD_ENCRYPTION_KEYS = []

    with pytest.raises(ImproperlyConfigured):
        stored(EncryptedTextField(), "token")

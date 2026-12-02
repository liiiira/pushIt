"""Model fields shared by every app."""

from typing import Any

from cryptography.fernet import Fernet, MultiFernet
from django.conf import settings
from django.core.exceptions import ImproperlyConfigured
from django.db import models


class EncryptedTextField(models.TextField):
    """Text encrypted at rest with Fernet (spec R7: platform tokens).

    The first key in ``FIELD_ENCRYPTION_KEYS`` encrypts; every key decrypts, so a
    new key can be put first and the old ones dropped once rows are re-saved.
    The stored value is ciphertext: never filter or order on this field.
    """

    def get_prep_value(self, value: Any) -> Any:
        value = super().get_prep_value(value)
        if value is None:
            return None
        return _fernet().encrypt(str(value).encode()).decode()

    def from_db_value(self, value: Any, expression: Any, connection: Any) -> Any:
        if value is None:
            return None
        return _fernet().decrypt(value.encode()).decode()


def _fernet() -> MultiFernet:
    keys = settings.FIELD_ENCRYPTION_KEYS
    if not keys:
        message = "FIELD_ENCRYPTION_KEYS must hold at least one Fernet key."
        raise ImproperlyConfigured(message)
    return MultiFernet([Fernet(key.encode()) for key in keys])

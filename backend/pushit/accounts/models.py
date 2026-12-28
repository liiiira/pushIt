from typing import ClassVar

from django.conf import settings
from django.db import models

from pushit.core.choices import AccountMode, Platform
from pushit.core.fields import EncryptedTextField
from pushit.core.models import BaseModel


class ConnectedAccount(BaseModel):
    """A creator's account on one platform (spec F2).

    Tokens are encrypted and never leave the server (spec R7). v1: one account
    per platform.
    """

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="connected_accounts",
    )
    platform = models.CharField(max_length=16, choices=Platform.choices)
    # Empty for an assisted account added without sign-in (C3 asks for none).
    handle = models.CharField(max_length=255, blank=True, default="")
    label = models.CharField(max_length=255, blank=True, default="")
    # A key such as "channel", "page" or "creator", not display text.
    account_type = models.CharField(max_length=32, blank=True, default="")
    mode = models.CharField(max_length=16, choices=AccountMode.choices)
    access_token = EncryptedTextField(null=True, blank=True)
    refresh_token = EncryptedTextField(null=True, blank=True)
    sign_in_expires_at = models.DateTimeField(null=True, blank=True)
    # Where the access token ends before the sign-in (Bluesky's): renewed
    # before a call (accounts.renewal).
    access_expires_at = models.DateTimeField(null=True, blank=True)
    # The sign_in_expires_at the creator was last reminded about: one reminder
    # per sign-in; a new sign-in brings a new expiry and re-arms it.
    reminded_expiry = models.DateTimeField(null=True, blank=True)

    class Meta:
        constraints: ClassVar[list] = [
            models.UniqueConstraint(
                fields=("user", "platform"), name="accounts_one_per_platform"
            ),
        ]

    def __str__(self) -> str:
        return f"{self.platform}:{self.handle or self.id}"

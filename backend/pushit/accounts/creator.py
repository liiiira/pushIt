"""What a TikTok account may post now (D7; docs/API.md §4.2)."""

import uuid

from pushit.accounts.renewal import check_refused_sign_in, fresh_credentials_for
from pushit.accounts.services import account_of
from pushit.core.choices import Platform
from pushit.core.errors import ValidationFailed
from pushit.platforms.adapter import PlatformError, TikTokCreator, TikTokCreatorInfo
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.registry import adapter_for
from pushit.users.models import User


def tiktok_creator(user: User, account_id: uuid.UUID) -> TikTokCreator:
    """Read from TikTok each time: the creator may change them in TikTok.
    TikTok's refusal is named by its reason, under `account`."""
    account = account_of(user, account_id)
    adapter = adapter_for(Platform(account.platform))
    if account.platform != Platform.TIKTOK or not isinstance(
        adapter, TikTokCreatorInfo
    ):
        message = "Only a TikTok account has these."
        raise ValidationFailed(message, fields={"id": ["not_tiktok"]})
    try:
        return _ask(adapter, account.id)
    except PlatformError as error:
        message = f"TikTok refused: {error}"
        raise ValidationFailed(
            message, fields={"account": [error.reason.value]}
        ) from error


def _ask(adapter: TikTokCreatorInfo, account_id: uuid.UUID) -> TikTokCreator:
    """A refused sign-in is renewed and TikTok asked once more, or ended here
    too, so the account shows as expired."""
    credentials = fresh_credentials_for(account_id)
    try:
        return adapter.creator(credentials)
    except PlatformError as error:
        if error.reason != TargetFailureReason.SIGN_IN_EXPIRED or not (
            check_refused_sign_in(account_id, credentials)
        ):
            raise
    return adapter.creator(fresh_credentials_for(account_id))

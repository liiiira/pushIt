"""Sign-up, sign-in and the account itself (spec F1)."""

import contextlib
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.tokens import RefreshToken

from pushit.core.errors import ValidationFailed
from pushit.users.models import User

MIN_PASSWORD_LENGTH = 8  # the app's validatePassword


def register(*, name: str, email: str, password: str, time_zone: str) -> User:
    fields: dict[str, list[str]] = {}
    if not name.strip():
        fields["name"] = ["required"]
    if len(password) < MIN_PASSWORD_LENGTH:
        fields["password"] = ["too_short"]
    if not is_time_zone(time_zone):
        fields["time_zone"] = ["unknown"]
    if User.objects.filter(email__iexact=email).exists():
        fields["email"] = ["taken"]
    if fields:
        message = "The account could not be created."
        raise ValidationFailed(message, fields=fields)
    return User.objects.create_user(
        email=email, name=name.strip(), password=password, time_zone=time_zone
    )


def authenticate(*, email: str, password: str) -> User:
    user = User.objects.filter(email__iexact=email, is_active=True).first()
    if user is None or not user.check_password(password):
        message = "That email and password do not match."
        raise ValidationFailed(message)
    return user


def tokens_for(user: User) -> dict[str, str]:
    refresh = RefreshToken.for_user(user)
    return {"access": str(refresh.access_token), "refresh": str(refresh)}


def sign_out(refresh: str) -> None:
    """Ends the refresh token. An invalid one is fine: the app clears its tokens."""
    with contextlib.suppress(TokenError):
        RefreshToken(refresh).blacklist()


def update_me(user: User, *, time_zone: str | None = None) -> User:
    if time_zone is not None:
        if not is_time_zone(time_zone):
            message = "Unknown time zone."
            raise ValidationFailed(message, fields={"time_zone": ["unknown"]})
        user.time_zone = time_zone
        user.save(update_fields=["time_zone", "updated_at"])
    return user


def delete_account(user: User) -> None:
    """Deletes the user and, by cascade, everything they own (spec F1, R12)."""
    user.delete()


def is_time_zone(name: str) -> bool:
    try:
        ZoneInfo(name)
    except (ZoneInfoNotFoundError, ValueError):
        return False
    return True

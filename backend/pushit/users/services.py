"""Sign-up, sign-in and the account itself (spec F1)."""

import datetime as dt

from django.core.cache import cache
from django.core.exceptions import ValidationError
from django.db import IntegrityError, transaction
from django.utils.encoding import force_str
from django.utils.http import urlsafe_base64_decode
from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.settings import api_settings
from rest_framework_simplejwt.token_blacklist.models import (
    BlacklistedToken,
    OutstandingToken,
)
from rest_framework_simplejwt.tokens import RefreshToken

from pushit.core.errors import Throttled, ValidationFailed, refused
from pushit.core.time_zones import zone_or_none
from pushit.users import emails, google
from pushit.users.models import User
from pushit.users.signals import email_verified, signed_out, user_joined

MIN_PASSWORD_LENGTH = 8  # the app's validatePassword
# One reset email per address per minute, so nobody can flood an inbox.
RESET_EMAIL_COOLDOWN = dt.timedelta(minutes=1)
# Wrong passwords an email takes before sign-in refuses it for a while, even
# with the right one, so a password cannot be guessed from many addresses.
SIGN_IN_FAILURES_ALLOWED = 10
SIGN_IN_LOCK = dt.timedelta(minutes=15)


def register(
    *, name: str, email: str, password: str, time_zone: str, referral_code: str = ""
) -> User:
    fields: dict[str, list[str]] = {}
    if not name.strip():
        fields["name"] = ["required"]
    if _too_short(password):
        fields["password"] = ["too_short"]
    if zone_or_none(time_zone) is None:
        fields["time_zone"] = ["unknown"]
    if User.objects.filter(email__iexact=email).exists():
        fields["email"] = ["taken"]
    message = "The account could not be created."
    if fields:
        raise ValidationFailed(message, fields=fields)
    try:
        with transaction.atomic():
            user = User.objects.create_user(
                email=email, name=name.strip(), password=password, time_zone=time_zone
            )
            user_joined.send(sender=User, user=user, referral_code=referral_code)
    except IntegrityError:
        # Another sign-up with this email got in after the check above.
        if not User.objects.filter(email__iexact=email).exists():
            raise
        raise ValidationFailed(message, fields={"email": ["taken"]}) from None
    emails.send_verification(user)
    return user


def resend_verification(user: User) -> None:
    if not user.is_email_verified:
        emails.send_verification(user)


def mark_email_verified(user: User) -> None:
    if user.is_email_verified:
        return
    with transaction.atomic():
        user.is_email_verified = True
        user.save(update_fields=["is_email_verified"])
        email_verified.send(sender=User, user=user)


def request_password_reset(email: str) -> None:
    """Emails a reset link if the address has an account; says nothing either way."""
    user = _active_user_with(email)
    if user is None:
        return
    cooldown = int(RESET_EMAIL_COOLDOWN.total_seconds())
    if cache.add(f"users:reset-email:{user.pk}", value=True, timeout=cooldown):
        emails.send_password_reset(user)


def set_new_password(user: User, password: str) -> None:
    """Sets the password and signs the user out everywhere."""
    if _too_short(password):
        raise refused("password", "too_short")
    user.set_password(password)
    user.save(update_fields=["password"])
    sign_out_everywhere(user)


def sign_out_everywhere(user: User) -> None:
    """Ends every refresh token of the user; access tokens expire within minutes."""
    for token in OutstandingToken.objects.filter(user=user):
        BlacklistedToken.objects.get_or_create(token=token)


def authenticate(*, email: str, password: str) -> User:
    failures = _sign_in_failures_key(email)
    if cache.get(failures, 0) >= SIGN_IN_FAILURES_ALLOWED:
        raise Throttled("Too many wrong passwords. Try again in 15 minutes.")
    user = _active_user_with(email)
    if user is None or not user.check_password(password):
        _count_failure(failures)
        message = "That email and password do not match."
        raise ValidationFailed(message, fields={"password": ["mismatch"]})
    cache.delete(failures)
    return user


def _sign_in_failures_key(email: str) -> str:
    return f"sign-in-failures:{email.strip().lower()}"


def _count_failure(key: str) -> None:
    """The window starts at the first wrong password; later ones keep it."""
    seconds = int(SIGN_IN_LOCK.total_seconds())
    if not cache.add(key, 1, timeout=seconds):
        try:
            cache.incr(key)
        except ValueError:  # expired between the two calls
            cache.set(key, 1, timeout=seconds)


def continue_with_google(
    *, id_token: str, time_zone: str, referral_code: str = ""
) -> User:
    """Signs in, or creates a verified account, from a Google ID token.

    An existing account that never verified its email loses its password: whoever
    registered it did not prove they own the address, and Google just did.
    """
    identity = google.verify(id_token)
    user = User.objects.filter(email__iexact=identity.email).first()
    if user is None:
        _require_time_zone(time_zone)
        try:
            with transaction.atomic():
                user = User.objects.create_user(
                    email=identity.email,
                    name=identity.name,
                    password=None,
                    time_zone=time_zone,
                    is_email_verified=True,
                )
                user_joined.send(sender=User, user=user, referral_code=referral_code)
                email_verified.send(sender=User, user=user)
        except IntegrityError:
            # A double tap: the other request made the account after the
            # lookup above. Sign in to it like any existing one.
            user = User.objects.filter(email__iexact=identity.email).first()
            if user is None:
                raise
        else:
            return user
    if not user.is_active:
        message = "This account is deactivated."
        raise ValidationFailed(message, fields={"id_token": ["deactivated"]})
    if not user.is_email_verified:
        with transaction.atomic():
            user.is_email_verified = True
            user.set_unusable_password()
            user.save(update_fields=["is_email_verified", "password"])
            email_verified.send(sender=User, user=user)
        sign_out_everywhere(user)
    return user


def tokens_for(user: User) -> dict[str, str]:
    refresh = RefreshToken.for_user(user)
    return {"access": str(refresh.access_token), "refresh": str(refresh)}


def sign_out(refresh: str, fcm_token: str = "") -> None:
    """Ends the refresh token, and its owner's pushes on this device. An
    invalid token is fine: the app clears its tokens anyway."""
    try:
        token = RefreshToken(refresh)
    except TokenError:
        return
    token.blacklist()
    user = User.objects.filter(pk=token.get(api_settings.USER_ID_CLAIM)).first()
    if user is not None:
        signed_out.send(sender=User, user=user, fcm_token=fcm_token)


def update_me(user: User, *, time_zone: str | None = None) -> User:
    if time_zone is not None:
        _require_time_zone(time_zone)
        user.time_zone = time_zone
        user.save(update_fields=["time_zone"])
    return user


def delete_account(user: User) -> None:
    """Deletes the user and, by cascade, everything they own (spec F1, R12)."""
    user.delete()


def _active_user_with(email: str) -> User | None:
    """Emails are unique whatever their case (User.email)."""
    return User.objects.filter(email__iexact=email, is_active=True).first()


def _require_time_zone(name: str) -> None:
    if zone_or_none(name) is None:
        message = "Unknown time zone."
        raise ValidationFailed(message, fields={"time_zone": ["unknown"]})


def _too_short(password: str) -> bool:
    return len(password) < MIN_PASSWORD_LENGTH


def user_from_link(uidb64: str) -> User | None:
    """The user an email link names (emails._link), if any."""
    try:
        return User.objects.filter(pk=force_str(urlsafe_base64_decode(uidb64))).first()
    except (ValueError, TypeError, OverflowError, UnicodeDecodeError, ValidationError):
        return None  # not base64, or not a UUID

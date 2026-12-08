"""Checks the ID token the app gets from Google (spec F1, "Continue with Google")."""

from dataclasses import dataclass

from django.conf import settings
from google.auth.transport import requests
from google.oauth2 import id_token

from pushit.core.errors import ValidationFailed


@dataclass(frozen=True)
class GoogleIdentity:
    email: str
    name: str


def verify(token: str) -> GoogleIdentity:
    """The verified email behind the token, or ValidationFailed.

    The audience must be one of our client ids: an empty list would let Google
    accept a token issued to any app, so no ids means Google sign-in is off.
    """
    client_ids = list(settings.GOOGLE_CLIENT_IDS)
    if not client_ids:
        message = "Google sign-in is not set up on this server."
        raise ValidationFailed(message, fields={"id_token": ["unavailable"]})
    try:
        claims = id_token.verify_oauth2_token(
            token, requests.Request(), audience=client_ids
        )
    except ValueError as error:
        message = "The Google token is not valid."
        raise ValidationFailed(message, fields={"id_token": ["invalid"]}) from error
    if not claims.get("email_verified") or not claims.get("email"):
        message = "Google has not verified this email."
        raise ValidationFailed(message, fields={"id_token": ["unverified_email"]})
    email = claims["email"]
    return GoogleIdentity(email=email, name=claims.get("name") or email.split("@")[0])

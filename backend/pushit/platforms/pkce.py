"""PKCE (RFC 7636): accounts keeps the verifier of an OAuth attempt and sends
its challenge; the platform checks one against the other."""

import base64
import hashlib


def pkce_challenge(verifier: str) -> str:
    """The S256 challenge: base64url of the verifier's SHA-256, unpadded."""
    digest = hashlib.sha256(verifier.encode()).digest()
    return base64.urlsafe_b64encode(digest).rstrip(b"=").decode()

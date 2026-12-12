"""Email links carry a secret in their path: logs show the route only."""

import logging

import pytest

from pushit.core.secret_paths import MaskSecretPaths, masked


@pytest.mark.parametrize(
    ("path", "shown"),
    [
        ("/verify-email/MTI/cz8-SECRET1234/", "/verify-email/…/"),
        ("/reset-password/MTI/cz8-SECRET1234/", "/reset-password/…/"),
        ("/reset-password/MTI/cz8-SECRET1234", "/reset-password/…/"),
        (
            "Bad Request: /reset-password/MTI/cz8-SECRET1234/",
            "Bad Request: /reset-password/…/",
        ),
        ("/api/v1/posts/7f1c", "/api/v1/posts/7f1c"),
        ("/oauth/youtube/callback", "/oauth/youtube/callback"),
    ],
)
def test_masked_keeps_the_route_and_drops_the_secret(path: str, shown: str) -> None:
    assert masked(path) == shown


def test_the_filter_masks_a_record_s_arguments() -> None:
    record = logging.LogRecord(
        "django.request",
        logging.WARNING,
        __file__,
        1,
        "%s: %s",
        ("Bad Request", "/reset-password/MTI/cz8-SECRET1234/"),
        None,
    )

    assert MaskSecretPaths().filter(record) is True
    assert record.getMessage() == "Bad Request: /reset-password/…/"

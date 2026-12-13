"""Errors services raise, and the one envelope every API error uses (API.md §2)."""

import logging
from typing import Any

from rest_framework import exceptions as drf
from rest_framework.response import Response
from rest_framework.views import exception_handler as drf_exception_handler

logger = logging.getLogger(__name__)

Fields = dict[str, list[str]]


class AppError(Exception):
    """Base of the errors services raise; the handler turns them into the envelope."""

    status_code = 500
    code = "server_error"

    def __init__(self, message: str = "", *, fields: Fields | None = None) -> None:
        self.message = message or self.code
        self.fields = fields
        super().__init__(self.message)


class NotFound(AppError):
    status_code = 404
    code = "not_found"


class LimitReached(AppError):
    """A plan limit: accounts, videos this month, or a plan feature."""

    status_code = 403
    code = "limit_reached"


class ValidationFailed(AppError):
    status_code = 400
    code = "validation"


class Throttled(AppError):
    """Too many tries; the same code as DRF's rate limits."""

    status_code = 429
    code = "throttled"


def refused(field: str, *codes: str) -> ValidationFailed:
    """A request refused for one field, with its codes (API.md §2)."""
    return ValidationFailed(f"{field}: {', '.join(codes)}", fields={field: [*codes]})


_CODE_BY_STATUS = {
    400: "validation",
    401: "unauthorized",
    403: "forbidden",
    404: "not_found",
    405: "method_not_allowed",
    406: "not_acceptable",
    415: "unsupported_media_type",
    429: "throttled",
}


def error_body(code: str, message: str, fields: Fields | None = None) -> dict:
    error: dict[str, Any] = {"code": code, "message": message}
    if fields:
        error["fields"] = fields
    return {"error": error}


def api_exception_handler(exc: Exception, context: dict) -> Response:
    """DRF's EXCEPTION_HANDLER: every error leaves the API in the same envelope."""
    if isinstance(exc, AppError):
        return Response(
            error_body(exc.code, exc.message, exc.fields), status=exc.status_code
        )

    response = drf_exception_handler(exc, context)
    if response is None:
        logger.error("Unhandled error in %s", context.get("view"), exc_info=exc)
        return Response(error_body("server_error", "Server error."), status=500)

    code = _CODE_BY_STATUS.get(response.status_code, "error")
    fields = _fields_of(exc) if code == "validation" else None
    response.data = error_body(code, _message_of(exc), fields)
    return response


def _message_of(exc: Exception) -> str:
    if isinstance(exc, drf.ValidationError):
        return "Invalid input."
    if isinstance(exc, drf.APIException):
        return str(exc.detail)
    return str(exc) or exc.__class__.__name__


def _fields_of(exc: Exception) -> Fields | None:
    if not isinstance(exc, drf.ValidationError):
        return None
    detail = exc.detail
    if isinstance(detail, dict):
        return {key: _codes_of(value) for key, value in detail.items()}
    return {"non_field_errors": _codes_of(detail)}


def _codes_of(detail: Any) -> list[str]:
    """DRF's codes (`required`, `invalid_choice`, ...), never its sentences.
    A list's or a nested serializer's errors give each code once."""
    if isinstance(detail, dict):
        detail = list(detail.values())
    if not isinstance(detail, list):
        return [getattr(detail, "code", None) or "invalid"]
    codes = [code for item in detail for code in _codes_of(item)]
    return list(dict.fromkeys(codes))

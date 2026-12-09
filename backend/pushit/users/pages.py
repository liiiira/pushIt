"""Server pages opened from the emails (docs/API.md §4.1)."""

from django.contrib.auth.tokens import default_token_generator
from django.http import HttpRequest, HttpResponse
from django.shortcuts import render
from django.views.decorators.http import require_GET, require_http_methods

from pushit.core.errors import ValidationFailed
from pushit.users import services
from pushit.users.tokens import email_verification_token


@require_GET
def verify_email(request: HttpRequest, uidb64: str, token: str) -> HttpResponse:
    user = services.user_from_link(uidb64)
    if user is None or not email_verification_token.check_token(user, token):
        return _invalid(request)
    services.mark_email_verified(user)
    return render(request, "users/email_verified.html")


@require_http_methods(["GET", "POST"])
def reset_password(request: HttpRequest, uidb64: str, token: str) -> HttpResponse:
    user = services.user_from_link(uidb64)
    if user is None or not default_token_generator.check_token(user, token):
        return _invalid(request)
    if request.method == "GET":
        return render(request, "users/reset_password.html")
    try:
        services.set_new_password(user, request.POST.get("password", ""))
    except ValidationFailed:
        error = f"Use at least {services.MIN_PASSWORD_LENGTH} characters."
        context = {"error": error}
        return render(request, "users/reset_password.html", context, status=400)
    return render(request, "users/password_changed.html")


def _invalid(request: HttpRequest) -> HttpResponse:
    return render(request, "users/link_invalid.html", status=400)

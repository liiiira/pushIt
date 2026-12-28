"""Browser pages of the OAuth round trip; the browser has no API token, so the
attempt in the cache says whose connection it is."""

from typing import ClassVar
from urllib.parse import urlencode

from django.conf import settings
from django.http import Http404, HttpRequest, HttpResponse, HttpResponseRedirect
from django.shortcuts import render
from django.views.decorators.cache import never_cache
from django.views.decorators.debug import sensitive_post_parameters
from django.views.decorators.http import require_GET, require_http_methods

from pushit.accounts import oauth, services
from pushit.core.choices import Platform
from pushit.platforms.adapter import PlatformError
from pushit.platforms.choices import TargetFailureReason


class AppRedirect(HttpResponseRedirect):
    """A redirect back into the app (pushit://)."""

    allowed_schemes: ClassVar[list[str]] = ["pushit"]


@require_http_methods(["GET", "POST"])
def sandbox_consent(request: HttpRequest) -> HttpResponse:
    """The sandbox's stand-in for a platform's consent screen."""
    if not settings.PLATFORMS_SANDBOX:
        raise Http404
    state = request.GET.get("state") or request.POST.get("state", "")
    attempt = oauth.peek(state)
    if attempt is None:
        return render(request, "accounts/link_invalid.html", status=400)
    if request.method == "GET":
        context = {"platform": Platform(attempt.platform).label, "state": state}
        return render(request, "accounts/sandbox_consent.html", context)
    if request.POST.get("answer") == "approve":
        url = services.platform_authorization_url(state, attempt)
        return HttpResponseRedirect(url)
    denied = urlencode({"error": "access_denied", "state": state})
    return HttpResponseRedirect(f"{attempt.redirect_uri}?{denied}")


@never_cache
@sensitive_post_parameters("password")
@require_http_methods(["GET", "POST"])
def password_sign_in(request: HttpRequest, platform: str) -> HttpResponse:
    """Where a platform without a consent page for pushIt signs the creator
    in: Bluesky, with their handle and an app password. Then it goes on as
    a platform's page would, to the callback with a code. The password stays
    out of Django's error reports, which are emailed to ADMINS."""
    state = request.GET.get("state") or request.POST.get("state", "")
    attempt = oauth.peek(state)
    adapter = services.password_sign_in(platform)
    if attempt is None or attempt.platform != platform or adapter is None:
        return render(request, "accounts/link_invalid.html", status=400)
    context = {"platform": Platform(platform).label, "state": state}
    if request.method == "GET":
        return render(request, "accounts/password_sign_in.html", context)
    context["identifier"] = request.POST.get("identifier", "")
    try:
        code = adapter.sign_in(
            identifier=context["identifier"], password=request.POST.get("password", "")
        )
    except PlatformError as error:
        context["error"] = _why(error, context["platform"])
        return render(request, "accounts/password_sign_in.html", context, status=400)
    query = urlencode({"state": state, "code": code})
    return HttpResponseRedirect(f"{attempt.redirect_uri}?{query}")


def _why(error: PlatformError, platform: str) -> str:
    """The adapter's words for a refusal never quote the platform's answer."""
    if error.reason == TargetFailureReason.NETWORK:
        return f"{platform} can't be reached right now. Try again in a minute."
    if error.reason == TargetFailureReason.REJECTED_BY_PLATFORM:
        return str(error)
    return f"{platform} refused the sign-in. Try again."


@require_GET
def oauth_callback(request: HttpRequest, platform: str) -> HttpResponse:
    return AppRedirect(
        services.come_back(
            platform=platform,
            state=request.GET.get("state", ""),
            code=request.GET.get("code"),
            error=request.GET.get("error"),
        )
    )

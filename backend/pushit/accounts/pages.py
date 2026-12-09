"""Browser pages of the OAuth round trip; the browser has no API token, so the
attempt in the cache says whose connection it is."""

from typing import ClassVar
from urllib.parse import urlencode

from django.conf import settings
from django.http import Http404, HttpRequest, HttpResponse, HttpResponseRedirect
from django.shortcuts import render
from django.views.decorators.http import require_GET, require_http_methods

from pushit.accounts import oauth, services
from pushit.core.choices import Platform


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

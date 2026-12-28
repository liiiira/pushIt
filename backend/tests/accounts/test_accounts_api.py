import datetime as dt
from typing import Any
from urllib.parse import parse_qs, urlencode, urlsplit

import pytest
from rest_framework.test import APIClient

from pushit.accounts.models import ConnectedAccount
from pushit.billing.choices import PlanTier
from pushit.billing.models import Subscription
from pushit.core.choices import AccountMode, Platform
from pushit.platforms import capabilities, registry
from pushit.platforms.adapter import Credentials
from pushit.platforms.capabilities import PlatformCapability
from pushit.platforms.choices import DeleteMethod
from pushit.platforms.sandbox import SandboxAdapter
from tests.clients import signed_in
from tests.contract import assert_shape
from tests.users.factories import UserFactory

APP = "pushit://oauth"


@pytest.fixture(autouse=True)
def _oauth_base(settings: Any) -> None:
    settings.OAUTH_REDIRECT_BASE_URL = "http://localhost:8000"


@pytest.fixture
def revoked(monkeypatch: pytest.MonkeyPatch) -> list[tuple[Platform, str]]:
    """Every token the adapters were asked to revoke."""
    calls: list[tuple[Platform, str]] = []

    def revoke(adapter: SandboxAdapter, credentials: Credentials) -> None:
        calls.append((adapter.capabilities.platform, credentials.access_token))

    monkeypatch.setattr(SandboxAdapter, "revoke", revoke)
    return calls


def connect(client: APIClient, platform: str, mode: str = "automatic"):
    return client.post(
        "/api/v1/accounts/connect", {"platform": platform, "mode": mode}, format="json"
    )


def query_of(url: str) -> dict[str, str]:
    return {key: values[0] for key, values in parse_qs(urlsplit(url).query).items()}


def approve(client: APIClient, authorization_url: str):
    """The creator taps Approve on the sandbox consent page."""
    page = client.get(authorization_url)
    assert page.status_code == 200
    state = query_of(authorization_url)["state"]
    approved = client.post(
        urlsplit(authorization_url).path, {"state": state, "answer": "approve"}
    )
    assert approved.status_code == 302
    return client.get(approved["Location"])


def finish(client: APIClient, back):
    """The app hands the callback's one-time result to the API."""
    assert back.status_code == 302
    assert back["Location"].startswith(f"{APP}?result=")
    return client.post(
        "/api/v1/accounts/oauth/complete",
        {"result": query_of(back["Location"])["result"]},
        format="json",
    )


def automatic_account(user, platform=Platform.YOUTUBE, **fields) -> ConnectedAccount:
    defaults = {
        "mode": AccountMode.AUTOMATIC,
        "handle": "@me",
        "label": "Me",
        "account_type": "channel",
        "access_token": "old-access",
        "refresh_token": "old-refresh",
        "sign_in_expires_at": None,
    }
    return ConnectedAccount.objects.create(
        user=user, platform=platform, **defaults | fields
    )


def set_plan(user, tier: PlanTier) -> None:
    Subscription.objects.update_or_create(user=user, defaults={"tier": tier})


@pytest.mark.django_db
class TestList:
    def test_lists_only_my_accounts_without_tokens(self, client, user) -> None:
        automatic_account(user)
        automatic_account(UserFactory(), handle="@someone")

        response = client.get("/api/v1/accounts")

        assert response.status_code == 200
        assert [a["handle"] for a in response.json()] == ["@me"]
        assert_shape(response.json(), "accounts_list.json")
        assert not [key for key in response.json()[0] if "token" in key]

    def test_health_comes_from_the_server(self, client, user) -> None:
        soon = dt.datetime.now(dt.UTC) + dt.timedelta(days=2)
        automatic_account(user, sign_in_expires_at=soon)

        assert client.get("/api/v1/accounts").json()[0]["health"] == "expiringSoon"

    def test_needs_a_signed_in_user(self) -> None:
        assert APIClient().get("/api/v1/accounts").status_code == 401


@pytest.mark.django_db
class TestConnectAutomatic:
    def test_returns_the_consent_page_then_the_app_finishes_it(
        self, client, user
    ) -> None:
        response = connect(client, "youtube")

        assert response.status_code == 200
        url = response.json()["authorization_url"]
        assert url.startswith("http://localhost:8000/oauth/sandbox/consent?")
        back = approve(client, url)
        assert not ConnectedAccount.objects.exists()
        finished = finish(client, back)

        account = ConnectedAccount.objects.get(user=user)
        assert finished.status_code == 200
        assert_shape(finished.json(), "accounts_oauth_complete.json")
        assert finished.json()["id"] == str(account.id)
        assert (account.platform, account.mode) == (
            Platform.YOUTUBE,
            AccountMode.AUTOMATIC,
        )
        assert account.handle == "@sandbox_youtube"
        assert account.access_token
        assert account.sign_in_expires_at is not None

    def test_a_callback_works_once(self, client, user) -> None:
        url = connect(client, "youtube").json()["authorization_url"]
        state = query_of(url)["state"]
        approved = client.post(
            urlsplit(url).path, {"state": state, "answer": "approve"}
        )

        first = client.get(approved["Location"])
        again = client.get(approved["Location"])

        assert first["Location"].startswith(f"{APP}?result=")
        assert again["Location"] == f"{APP}?error=expired"

    def test_a_result_works_once(self, client) -> None:
        back = approve(client, connect(client, "youtube").json()["authorization_url"])

        assert finish(client, back).status_code == 200
        again = finish(client, back)

        assert again.status_code == 400
        assert again.json()["error"]["code"] == "validation"

    def test_only_the_creator_who_started_can_finish(self, client) -> None:
        """Someone who sends their own consent link to a victim never gets the
        victim's account: the callback links nothing, its result reaches only
        the device that approved, and that app is signed in as someone else."""
        url = connect(client, "youtube").json()["authorization_url"]
        back = approve(APIClient(), url)
        victim = signed_in(UserFactory())

        refused = finish(victim, back)

        assert refused.status_code == 400
        assert not ConnectedAccount.objects.exists()

    def test_finishing_needs_a_signed_in_user(self, client) -> None:
        back = approve(client, connect(client, "youtube").json()["authorization_url"])

        assert finish(APIClient(), back).status_code == 401

    def test_denying_opens_the_app_with_denied(self, client, user) -> None:
        url = connect(client, "youtube").json()["authorization_url"]
        state = query_of(url)["state"]

        denied = client.post(urlsplit(url).path, {"state": state, "answer": "deny"})
        back = client.get(denied["Location"])

        assert back["Location"] == f"{APP}?error=denied"
        assert not ConnectedAccount.objects.exists()

    def test_a_code_the_platform_refuses_is_rejected(
        self, client, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setenv(
            "PUSHIT_SANDBOX_FAILURES", "youtube:exchange_code:rejectedByPlatform"
        )
        url = connect(client, "youtube").json()["authorization_url"]

        refused = finish(client, approve(client, url))

        assert refused.status_code == 400
        assert refused.json()["error"]["fields"] == {"result": ["rejected"]}
        assert not ConnectedAccount.objects.exists()

    def test_the_callback_of_another_platform_is_refused(self, client) -> None:
        url = connect(client, "youtube").json()["authorization_url"]
        state = query_of(url)["state"]

        back = client.get(f"/oauth/linkedin/callback?code=x&state={state}")

        assert back["Location"] == f"{APP}?error=expired"

    def test_the_link_does_not_depend_on_reading_the_attempt_back(
        self, client, settings: Any
    ) -> None:
        """The cache may drop the attempt at once; the link is still made."""
        settings.CACHES = {
            "default": {"BACKEND": "django.core.cache.backends.dummy.DummyCache"}
        }

        response = connect(client, "youtube")

        assert response.status_code == 200
        assert query_of(response.json()["authorization_url"])["state"]

    def test_an_unknown_consent_state_is_an_invalid_link(self, client) -> None:
        assert client.get("/oauth/sandbox/consent?state=nope").status_code == 400

    def test_a_real_adapter_sends_the_app_to_the_platform_s_own_page(
        self, client, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        class RealPlatform:
            """Not the sandbox: no consent page of ours."""

            capabilities = SandboxAdapter(Platform.YOUTUBE).capabilities

            def authorization_url(
                self, *, state: str, redirect_uri: str, code_challenge: str
            ) -> str:
                query = {
                    "state": state,
                    "redirect_uri": redirect_uri,
                    "code_challenge": code_challenge,
                }
                return f"https://platform.example/authorize?{urlencode(query)}"

        monkeypatch.setitem(registry._REAL, Platform.YOUTUBE, RealPlatform())

        url = connect(client, "youtube").json()["authorization_url"]

        assert url.startswith("https://platform.example/authorize?")
        query = query_of(url)
        assert query["redirect_uri"] == "http://localhost:8000/oauth/youtube/callback"
        assert query["state"]
        assert query["code_challenge"]

    def test_the_redirect_uri_is_the_same_at_both_steps(
        self, client, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        seen: list[str] = []
        adapter = type(registry.adapter_for(Platform.YOUTUBE))
        exchange = adapter.exchange_code

        def spy(self, *, code: str, redirect_uri: str, code_verifier: str):
            seen.append(redirect_uri)
            return exchange(
                self, code=code, redirect_uri=redirect_uri, code_verifier=code_verifier
            )

        monkeypatch.setattr(adapter, "exchange_code", spy)
        finish(
            client,
            approve(client, connect(client, "youtube").json()["authorization_url"]),
        )

        assert seen == ["http://localhost:8000/oauth/youtube/callback"]


@pytest.mark.django_db
class TestConnectRules:
    """The order matters: a request that can never work must not be sold a plan."""

    def test_automatic_on_an_assisted_platform_is_invalid_even_at_the_limit(
        self, client, user, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        """No platform is assisted only today; TikTok was until December 2026."""
        monkeypatch.setitem(
            capabilities._CAPABILITIES,
            Platform.TIKTOK,
            PlatformCapability(
                platform=Platform.TIKTOK,
                publish_method=AccountMode.ASSISTED,
                delete_method=DeleteMethod.ASSISTED,
            ),
        )
        for platform in (Platform.YOUTUBE, Platform.FACEBOOK, Platform.LINKEDIN):
            automatic_account(user, platform=platform)

        response = connect(client, "tiktok", "automatic")

        assert response.status_code == 400
        assert response.json()["error"]["code"] == "validation"

    def test_x_needs_a_paid_plan(self, client, user) -> None:
        assert connect(client, "x").status_code == 403
        set_plan(user, PlanTier.PRO)
        assert connect(client, "x").status_code == 200

    def test_the_account_limit_counts_other_platforms_and_expired_ones(
        self, client, user
    ) -> None:
        expired = dt.datetime.now(dt.UTC) - dt.timedelta(days=1)
        automatic_account(user, platform=Platform.YOUTUBE, sign_in_expires_at=expired)
        automatic_account(user, platform=Platform.FACEBOOK)
        automatic_account(user, platform=Platform.LINKEDIN)

        over = connect(client, "bluesky")
        same_platform = connect(client, "youtube")

        assert over.status_code == 403
        assert over.json()["error"]["code"] == "limit_reached"
        assert same_platform.status_code == 200

    def test_the_limit_is_checked_again_when_the_creator_comes_back(
        self, client, user
    ) -> None:
        automatic_account(user, platform=Platform.YOUTUBE)
        automatic_account(user, platform=Platform.FACEBOOK)
        url = connect(client, "bluesky").json()["authorization_url"]
        automatic_account(user, platform=Platform.LINKEDIN)

        refused = finish(client, approve(client, url))

        assert refused.status_code == 403
        assert refused.json()["error"]["code"] == "limit_reached"
        assert not ConnectedAccount.objects.filter(platform=Platform.BLUESKY).exists()

    def test_a_connection_that_loses_the_race_revokes_its_new_tokens(
        self, client, user, revoked, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        automatic_account(user, platform=Platform.YOUTUBE)
        automatic_account(user, platform=Platform.FACEBOOK)
        back = approve(client, connect(client, "bluesky").json()["authorization_url"])
        adapter = type(registry.adapter_for(Platform.BLUESKY))
        exchange = adapter.exchange_code

        def meanwhile(self, **kwargs: str):
            # Another device connects a third account during the exchange.
            automatic_account(user, platform=Platform.LINKEDIN)
            return exchange(self, **kwargs)

        monkeypatch.setattr(adapter, "exchange_code", meanwhile)

        refused = finish(client, back)

        assert refused.status_code == 403
        assert [platform for platform, _ in revoked] == [Platform.BLUESKY]
        assert not ConnectedAccount.objects.filter(platform=Platform.BLUESKY).exists()

    def test_an_unknown_platform_or_mode_is_invalid(self, client) -> None:
        assert connect(client, "myspace").status_code == 400
        assert connect(client, "youtube", "manual").status_code == 400


@pytest.mark.django_db
class TestConnectAssisted:
    def test_adds_the_account_without_signing_in(self, client, user) -> None:
        response = connect(client, "instagram", "assisted")

        assert response.status_code == 201
        assert_shape(response.json(), "accounts_connect_assisted.json")
        assert response.json()["mode"] == "assisted"
        assert response.json()["health"] == "connected"
        account = ConnectedAccount.objects.get(user=user)
        assert account.access_token is None

    def test_replacing_an_automatic_account_revokes_its_tokens(
        self, client, user, revoked, django_capture_on_commit_callbacks
    ) -> None:
        old = automatic_account(
            user, platform=Platform.YOUTUBE, access_expires_at=dt.datetime.now(dt.UTC)
        )

        with django_capture_on_commit_callbacks(execute=True):
            response = connect(client, "youtube", "assisted")

        assert response.json()["id"] == str(old.id)
        old.refresh_from_db()
        assert (
            old.mode,
            old.access_token,
            old.refresh_token,
            old.access_expires_at,
        ) == (AccountMode.ASSISTED, None, None, None)
        assert revoked == [(Platform.YOUTUBE, "old-access")]


@pytest.mark.django_db
class TestReconnect:
    def test_signs_in_again_on_the_same_account(
        self, client, user, revoked, django_capture_on_commit_callbacks
    ) -> None:
        old = automatic_account(user, sign_in_expires_at=dt.datetime.now(dt.UTC))

        response = client.post(f"/api/v1/accounts/{old.id}/reconnect")
        back = approve(client, response.json()["authorization_url"])
        with django_capture_on_commit_callbacks(execute=True):
            finished = finish(client, back)

        assert finished.json()["id"] == str(old.id)
        old.refresh_from_db()
        assert old.access_token != "old-access"
        assert old.sign_in_expires_at > dt.datetime.now(dt.UTC)
        assert revoked == [(Platform.YOUTUBE, "old-access")]

    def test_an_assisted_account_has_nothing_to_renew(self, client, user) -> None:
        account = ConnectedAccount.objects.create(
            user=user, platform=Platform.INSTAGRAM, mode=AccountMode.ASSISTED
        )

        response = client.post(f"/api/v1/accounts/{account.id}/reconnect")

        assert response.status_code == 400
        assert response.json()["error"]["fields"] == {"id": ["assisted"]}

    def test_someone_elses_account_is_not_found(self, client) -> None:
        theirs = automatic_account(UserFactory())

        assert client.post(f"/api/v1/accounts/{theirs.id}/reconnect").status_code == 404
        assert client.delete(f"/api/v1/accounts/{theirs.id}").status_code == 404


@pytest.mark.django_db
class TestDisconnect:
    def test_deletes_the_account_and_revokes_its_tokens(
        self, client, user, revoked, django_capture_on_commit_callbacks
    ) -> None:
        account = automatic_account(user)

        with django_capture_on_commit_callbacks(execute=True):
            response = client.delete(f"/api/v1/accounts/{account.id}")

        assert response.status_code == 204
        assert not ConnectedAccount.objects.exists()
        assert revoked == [(Platform.YOUTUBE, "old-access")]

    def test_a_platform_outage_does_not_block_it(
        self,
        client,
        user,
        monkeypatch: pytest.MonkeyPatch,
        django_capture_on_commit_callbacks,
    ) -> None:
        monkeypatch.setenv("PUSHIT_SANDBOX_FAILURES", "youtube:revoke:network")
        account = automatic_account(user)

        with django_capture_on_commit_callbacks(execute=True):
            response = client.delete(f"/api/v1/accounts/{account.id}")

        assert response.status_code == 204
        assert not ConnectedAccount.objects.exists()

    def test_deleting_the_user_revokes_every_token(
        self, user, revoked, django_capture_on_commit_callbacks
    ) -> None:
        automatic_account(user, platform=Platform.YOUTUBE)
        automatic_account(user, platform=Platform.LINKEDIN, access_token="li-access")

        with django_capture_on_commit_callbacks(execute=True):
            user.delete()

        assert sorted(revoked) == [
            (Platform.LINKEDIN, "li-access"),
            (Platform.YOUTUBE, "old-access"),
        ]

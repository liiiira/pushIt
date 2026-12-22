"""Who speaks for each platform (docs/BACKEND.md §5, Sandbox platforms).

The sandbox stands in for every platform in local runs and tests. Production
never uses it: a platform without a real adapter is unavailable there.
"""

import datetime as dt
from typing import Any

import pytest
from django.test import Client
from django.utils import timezone

from pushit.accounts.tasks import keep_sign_ins_fresh
from pushit.activity.choices import ActivityKind
from pushit.activity.models import ActivityItem
from pushit.core.choices import Platform
from pushit.platforms import registry
from pushit.platforms.adapter import PlatformError
from pushit.platforms.bluesky import BlueskyAdapter
from pushit.platforms.choices import TargetFailureReason
from pushit.platforms.instagram import InstagramAdapter
from pushit.platforms.sandbox import SandboxAdapter
from pushit.platforms.tiktok import TikTokAdapter
from pushit.platforms.youtube import YoutubeAdapter
from pushit.posts.choices import TargetStatus
from pushit.publishing import deletion, pipeline, stats
from pushit.publishing.choices import DeletionOutcome, EditOutcome
from pushit.publishing.editing import edit_everywhere
from pushit.publishing.models import DeletionStep
from tests.clients import signed_in
from tests.posts.factories import AccountFactory, TargetFactory
from tests.production import start_production
from tests.users.factories import UserFactory


@pytest.fixture
def no_sandbox(settings: Any) -> None:
    settings.PLATFORMS_SANDBOX = False


def test_the_sandbox_stands_in_for_every_platform_in_tests() -> None:
    for platform in Platform:
        assert registry.is_available(platform)
        assert isinstance(registry.adapter_for(platform), SandboxAdapter)


def test_only_a_sandboxed_platform_has_our_consent_page(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setitem(
        registry._REAL, Platform.INSTAGRAM, SandboxAdapter(Platform.INSTAGRAM)
    )

    assert registry.has_our_consent_page(Platform.YOUTUBE)
    assert not registry.has_our_consent_page(Platform.INSTAGRAM)


@pytest.fixture
def youtube_keys(settings: Any) -> None:
    settings.YOUTUBE_CLIENT_ID = "client"
    settings.YOUTUBE_CLIENT_SECRET = "secret"


@pytest.mark.usefixtures("youtube_keys")
def test_with_its_keys_youtube_is_real_and_the_others_stay_sandboxed() -> None:
    assert isinstance(registry.adapter_for(Platform.YOUTUBE), YoutubeAdapter)
    assert not registry.has_our_consent_page(Platform.YOUTUBE)
    for platform in set(Platform) - {Platform.YOUTUBE}:
        assert isinstance(registry.adapter_for(platform), SandboxAdapter)
        assert registry.has_our_consent_page(platform)


@pytest.fixture
def meta_keys(settings: Any) -> None:
    settings.META_APP_ID = "app"
    settings.META_APP_SECRET = "secret"
    settings.META_LOGIN_CONFIG_ID = "config"


@pytest.mark.usefixtures("meta_keys")
def test_with_its_keys_instagram_is_real() -> None:
    assert isinstance(registry.adapter_for(Platform.INSTAGRAM), InstagramAdapter)
    assert not registry.has_our_consent_page(Platform.INSTAGRAM)
    assert isinstance(registry.adapter_for(Platform.YOUTUBE), SandboxAdapter)


def test_once_turned_on_bluesky_is_real(settings: Any) -> None:
    """It needs no keys of pushIt's: each creator brings an app password."""
    settings.BLUESKY_ENABLED = True

    assert isinstance(registry.adapter_for(Platform.BLUESKY), BlueskyAdapter)
    assert not registry.has_our_consent_page(Platform.BLUESKY)
    assert isinstance(registry.adapter_for(Platform.YOUTUBE), SandboxAdapter)


def test_bluesky_stays_sandboxed_until_turned_on() -> None:
    assert isinstance(registry.adapter_for(Platform.BLUESKY), SandboxAdapter)


def test_with_its_keys_tiktok_is_real(settings: Any) -> None:
    settings.TIKTOK_CLIENT_KEY = "key"
    settings.TIKTOK_CLIENT_SECRET = "secret"
    settings.TIKTOK_REDIRECT_URI = "https://pages.example/pushit/tiktok/"

    assert isinstance(registry.adapter_for(Platform.TIKTOK), TikTokAdapter)
    assert not registry.has_our_consent_page(Platform.TIKTOK)
    assert isinstance(registry.adapter_for(Platform.YOUTUBE), SandboxAdapter)


def test_without_its_keys_tiktok_is_sandboxed() -> None:
    assert isinstance(registry.adapter_for(Platform.TIKTOK), SandboxAdapter)


@pytest.mark.usefixtures("youtube_keys", "no_sandbox")
def test_with_its_keys_youtube_works_without_the_sandbox() -> None:
    assert [platform for platform in Platform if registry.is_available(platform)] == [
        Platform.YOUTUBE
    ]


@pytest.mark.usefixtures("no_sandbox")
def test_without_the_sandbox_a_platform_with_no_adapter_is_unavailable() -> None:
    assert not registry.is_available(Platform.YOUTUBE)
    with pytest.raises(registry.PlatformUnavailableError):
        registry.adapter_for(Platform.YOUTUBE)


@pytest.mark.django_db
@pytest.mark.usefixtures("no_sandbox")
def test_connecting_an_unavailable_platform_is_refused_before_any_plan_rule() -> None:
    client = signed_in(UserFactory())

    # X on Free would be `limit_reached`: a request that can never work is
    # refused first, so the app never offers an upgrade for it.
    response = client.post(
        "/api/v1/accounts/connect",
        {"platform": "x", "mode": "automatic"},
        format="json",
    )

    assert response.status_code == 400
    error = response.json()["error"]
    assert (error["code"], error["fields"]) == (
        "validation",
        {"platform": ["unavailable"]},
    )


@pytest.mark.django_db
@pytest.mark.usefixtures("no_sandbox")
def test_reconnecting_an_unavailable_platform_is_refused() -> None:
    account = AccountFactory()
    client = signed_in(account.user)

    response = client.post(f"/api/v1/accounts/{account.pk}/reconnect")

    assert response.status_code == 400
    error = response.json()["error"]
    assert (error["code"], error["fields"]) == (
        "validation",
        {"platform": ["unavailable"]},
    )


@pytest.mark.django_db
@pytest.mark.usefixtures("no_sandbox")
def test_the_sandbox_consent_page_is_gone_without_the_sandbox() -> None:
    response = Client().get("/oauth/sandbox/consent", {"state": "anything"})

    assert response.status_code == 404


def test_production_refuses_the_platform_sandbox() -> None:
    result = start_production(PLATFORMS_SANDBOX="true")

    assert "PLATFORMS_SANDBOX must be off in production" in result.stderr


@pytest.mark.django_db
@pytest.mark.usefixtures("no_sandbox")
class TestDataOnAnUnavailablePlatform:
    """Accounts and targets made while a platform had an adapter (a copied
    database, a real adapter withdrawn): its calls fail like the platform's
    own errors, as `unknown`, and never crash the caller."""

    def test_asking_for_its_adapter_is_a_platform_error(self) -> None:
        with pytest.raises(PlatformError) as raised:
            registry.adapter_for(Platform.YOUTUBE)

        assert raised.value.reason == TargetFailureReason.UNKNOWN

    def test_renewal_goes_on_past_it_and_still_reminds(
        self, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        monkeypatch.setitem(
            registry._REAL, Platform.INSTAGRAM, SandboxAdapter(Platform.INSTAGRAM)
        )
        ending = timezone.now() + dt.timedelta(days=3)
        stranded = AccountFactory(refresh_token="1//r", sign_in_expires_at=ending)
        renewable = AccountFactory(
            platform=Platform.INSTAGRAM, refresh_token="1//r", sign_in_expires_at=ending
        )

        keep_sign_ins_fresh()

        renewable.refresh_from_db()
        stranded.refresh_from_db()
        assert renewable.sign_in_expires_at > ending
        # An outage, not a refusal: the sign-in is kept for a later run.
        assert stranded.refresh_token == "1//r"
        assert ActivityItem.objects.filter(
            user=stranded.user, kind=ActivityKind.RECONNECT_NEEDED
        ).exists()

    def test_a_due_target_fails(self) -> None:
        target = TargetFactory()

        for target_id in pipeline.take_due_targets():
            pipeline.publish(target_id)

        target.refresh_from_db()
        assert (target.status, target.failure_reason) == (
            TargetStatus.FAILED,
            TargetFailureReason.UNKNOWN,
        )

    def test_statistics_wait_for_the_next_run(self) -> None:
        target = TargetFactory(status=TargetStatus.PUBLISHED, remote_id="v1")

        stats.refresh_stats(target.pk)

        target.refresh_from_db()
        assert (target.status, target.stats_refreshed_at) == (
            TargetStatus.PUBLISHED,
            None,
        )

    def test_statistics_leave_it_out_of_the_queue(
        self, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        """Never refreshed, its targets would come first every run, and past a
        batch of them no other platform's numbers would be asked for."""
        monkeypatch.setitem(
            registry._REAL, Platform.INSTAGRAM, SandboxAdapter(Platform.INSTAGRAM)
        )
        TargetFactory(status=TargetStatus.PUBLISHED, remote_id="v1")
        reachable = TargetFactory(
            status=TargetStatus.PUBLISHED, remote_id="v2", platform=Platform.INSTAGRAM
        )

        assert stats.stats_due() == [reachable.pk]

    def test_a_processing_target_fails(self) -> None:
        target = TargetFactory(status=TargetStatus.PROCESSING, remote_id="v1")

        pipeline.refresh_status(target.pk)

        target.refresh_from_db()
        assert (target.status, target.failure_reason) == (
            TargetStatus.FAILED,
            TargetFailureReason.UNKNOWN,
        )

    def test_a_deletion_step_fails(self, django_capture_on_commit_callbacks) -> None:
        target = TargetFactory(status=TargetStatus.PUBLISHED, remote_id="v1")
        queued: list = []
        with django_capture_on_commit_callbacks(execute=True):
            deletion.start_deletion(
                target.post.user, target.post_id, queue=queued.append
            )

        deletion.delete_step(queued[0])

        assert DeletionStep.objects.get(pk=queued[0]).outcome == (
            DeletionOutcome.FAILED
        )

    def test_an_edit_fails_there(self) -> None:
        target = TargetFactory(status=TargetStatus.PUBLISHED, remote_id="v1")

        results = edit_everywhere(
            target.post.user, target.post_id, title="New title", caption=None
        )

        assert [(r.platform, r.outcome) for r in results] == [
            (Platform.YOUTUBE, EditOutcome.FAILED)
        ]

    def test_disconnecting_never_fails_on_the_revocation(
        self, django_capture_on_commit_callbacks
    ) -> None:
        account = AccountFactory()
        client = signed_in(account.user)

        with django_capture_on_commit_callbacks(execute=True):
            response = client.delete(f"/api/v1/accounts/{account.pk}")

        assert response.status_code == 204

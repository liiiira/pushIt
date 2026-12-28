"""Edit everywhere (docs/API.md §4.6, Edit; spec F11)."""

import datetime as dt
from typing import Any

import pytest
import time_machine

from pushit.accounts.choices import AccountHealth
from pushit.accounts.services import health_of
from pushit.core.choices import Platform
from pushit.platforms.adapter import Credentials, PublishRequest
from pushit.platforms.sandbox import FAILURES_VARIABLE, SandboxAdapter
from pushit.posts.choices import TargetStatus
from pushit.posts.content import Copy
from pushit.posts.models import Post, PostTarget
from pushit.publishing import editing
from tests.clients import signed_in
from tests.contract import assert_shape
from tests.platforms.dead_tokens import kill
from tests.posts.factories import AccountFactory, PostFactory, TargetFactory
from tests.users.factories import UserFactory

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("frozen")]

NOW = dt.datetime(2026, 12, 6, 12, 0, tzinfo=dt.UTC)


@pytest.fixture
def edits(monkeypatch: pytest.MonkeyPatch) -> list[tuple]:
    """Every edit a platform was asked for: (platform, title, caption)."""
    asked: list[tuple] = []

    class Spy(SandboxAdapter):
        def edit(self, credentials, post_id, *, title, caption):
            asked.append((self._platform.value, title, caption))
            return super().edit(credentials, post_id, title=title, caption=caption)

    monkeypatch.setattr(editing, "adapter_for", Spy)
    return asked


def edit(post: Post, body: dict, *, as_user=None):
    client = signed_in(as_user or post.user)
    return client.post(f"/api/v1/posts/{post.pk}/edit", body, format="json")


def outcomes(response) -> dict[str, str]:
    return {item["platform"]: item["outcome"] for item in response.json()}


def on_platform(post: Post, platform: Platform, **fields: Any) -> PostTarget:
    """A target the sandbox has the post for."""
    target = TargetFactory(
        post=post,
        platform=platform,
        account=AccountFactory(user=post.user, platform=platform),
        status=fields.pop("status", TargetStatus.PUBLISHED),
        **fields,
    )
    remote = SandboxAdapter(platform).publish(
        Credentials("access", None, None),
        PublishRequest(reference=str(target.pk), video_url="", caption=""),
    )
    PostTarget.objects.filter(pk=target.pk).update(remote_id=remote.post_id)
    return target


def test_a_platform_not_yet_published_takes_the_whole_edit(edits) -> None:
    post = PostFactory()
    TargetFactory(post=post, scheduled_at=NOW + dt.timedelta(days=1))
    TargetFactory(post=post, platform=Platform.TIKTOK, status=TargetStatus.FAILED)

    response = edit(post, {"title": "New title", "caption": "New caption"})

    assert response.status_code == 200
    assert_shape(response.json(), "posts_edit.json")
    assert outcomes(response) == {"youtube": "applied", "tiktok": "applied"}
    assert edits == []
    post.refresh_from_db()
    assert (post.title, post.caption) == ("New title", "New caption")
    assert post.copies == []


def test_a_published_platform_follows_its_capabilities(edits) -> None:
    post = PostFactory()
    on_platform(post, Platform.YOUTUBE)
    on_platform(post, Platform.FACEBOOK)
    on_platform(post, Platform.THREADS)

    response = edit(post, {"title": "New title", "caption": "New caption"})

    assert outcomes(response) == {
        "youtube": "applied",
        "facebook": "applied",
        "threads": "notSupported",
    }
    assert sorted(edits) == [
        ("facebook", None, "New caption"),
        ("youtube", "New title", "New caption"),
    ]


def test_a_field_the_platform_cannot_edit_is_not_supported(edits) -> None:
    post = PostFactory()
    on_platform(post, Platform.FACEBOOK)

    response = edit(post, {"title": "New title"})

    assert outcomes(response) == {"facebook": "notSupported"}
    assert edits == []


def test_a_post_still_processing_is_edited_on_the_platform(edits) -> None:
    post = PostFactory()
    on_platform(post, Platform.YOUTUBE, status=TargetStatus.PROCESSING)

    response = edit(post, {"caption": "New caption"})

    assert outcomes(response) == {"youtube": "applied"}
    assert edits == [("youtube", None, "New caption")]


def test_a_refusal_fails_that_platform_only(monkeypatch, edits) -> None:
    monkeypatch.setenv(FAILURES_VARIABLE, "youtube:edit:rejectedByPlatform")
    post = PostFactory()
    on_platform(post, Platform.YOUTUBE)
    on_platform(post, Platform.FACEBOOK)

    response = edit(post, {"caption": "New caption"})

    assert outcomes(response) == {"youtube": "failed", "facebook": "applied"}
    post.refresh_from_db()
    assert post.caption == "New caption"


def test_an_expired_account_fails(edits) -> None:
    post = PostFactory()
    target = on_platform(post, Platform.YOUTUBE)
    target.account.refresh_token = None
    target.account.sign_in_expires_at = NOW - dt.timedelta(days=1)
    target.account.save()

    response = edit(post, {"caption": "New caption"})

    assert outcomes(response) == {"youtube": "failed"}
    assert edits == []


def test_a_sign_in_the_platform_ended_fails_and_expires_the_account(edits) -> None:
    post = PostFactory()
    target = on_platform(post, Platform.YOUTUBE)
    kill("access")

    response = edit(post, {"caption": "New caption"})

    assert outcomes(response) == {"youtube": "failed"}
    target.account.refresh_from_db()
    assert health_of(target.account) == AccountHealth.EXPIRED


def test_removed_platforms_are_not_listed(edits) -> None:
    post = PostFactory()
    TargetFactory(post=post, status=TargetStatus.REMOVED)
    TargetFactory(post=post, platform=Platform.TIKTOK)

    response = edit(post, {"caption": "New caption"})

    assert list(outcomes(response)) == ["tiktok"]


def test_the_post_is_marked_changed() -> None:
    with time_machine.travel(NOW - dt.timedelta(hours=1), tick=False):
        post = PostFactory()
        TargetFactory(post=post)

    edit(post, {"caption": "New caption"})

    post.refresh_from_db()
    assert post.updated_at == NOW


def test_any_post_keeps_its_new_title() -> None:
    post = PostFactory()
    TargetFactory(post=post, platform=Platform.TIKTOK)

    edit(post, {"title": "New title"})

    post.refresh_from_db()
    assert (post.title, post.copies) == ("New title", [])


def test_a_new_title_only_stays_in_pushit_where_platforms_have_none(edits) -> None:
    post = PostFactory(title="Old title")
    on_platform(post, Platform.TIKTOK)

    response = edit(post, {"title": "New title"})

    assert outcomes(response) == {"tiktok": "notSupported"}
    assert edits == []
    post.refresh_from_db()
    assert post.title == "New title"


def test_youtubes_own_text_follows_the_new_caption() -> None:
    copies = [{"platform": "youtube", "title": None, "text": "YouTube's own"}]
    post = PostFactory(copies=copies)
    TargetFactory(post=post)

    edit(post, {"caption": "New caption"})

    post.refresh_from_db()
    assert post.copies == [Copy(Platform.YOUTUBE, None, "New caption")]


def test_other_copies_keep_their_own_text() -> None:
    copies = [{"platform": "tiktok", "title": None, "text": "TikTok's own"}]
    post = PostFactory(copies=copies)
    TargetFactory(post=post, platform=Platform.TIKTOK)

    edit(post, {"caption": "New caption"})

    post.refresh_from_db()
    assert post.copies == [Copy(Platform.TIKTOK, None, "TikTok's own")]


@pytest.mark.parametrize(
    "body", [{}, {"title": None, "caption": None}, {"title": "x" * 101}]
)
def test_an_edit_without_a_fitting_field_is_refused(body: dict) -> None:
    post = PostFactory()
    TargetFactory(post=post)

    response = edit(post, body)

    assert (response.status_code, response.json()["error"]["code"]) == (
        400,
        "validation",
    )


def test_a_draft_is_refused() -> None:
    post = PostFactory(is_draft=True)

    response = edit(post, {"caption": "New caption"})

    assert response.status_code == 400
    post.refresh_from_db()
    assert post.caption != "New caption"


def test_a_post_of_someone_else_is_not_found() -> None:
    post = PostFactory()
    TargetFactory(post=post)

    response = edit(post, {"caption": "New caption"}, as_user=UserFactory())

    assert response.status_code == 404
    post.refresh_from_db()
    assert post.caption != "New caption"


def test_a_caption_too_long_for_a_platform_changes_nothing(edits) -> None:
    """Bluesky would post it cut, with no word about it."""
    post = PostFactory()
    on_platform(post, Platform.YOUTUBE)
    TargetFactory(
        post=post, platform=Platform.BLUESKY, scheduled_at=NOW + dt.timedelta(days=1)
    )

    response = edit(post, {"title": "New title", "caption": "a" * 301})

    assert response.status_code == 400
    assert response.json()["error"]["fields"] == {"caption": ["captionTooLong"]}
    assert edits == []
    before = (post.title, post.caption)
    post.refresh_from_db()
    assert (post.title, post.caption) == before


def test_a_new_title_alone_leaves_a_long_caption_be(edits) -> None:
    """A post scheduled before pushIt checked lengths can still be renamed."""
    post = PostFactory(caption="a" * 301)
    TargetFactory(
        post=post, platform=Platform.BLUESKY, scheduled_at=NOW + dt.timedelta(days=1)
    )

    assert edit(post, {"title": "New title"}).status_code == 200

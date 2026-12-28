import datetime as dt
import threading
import uuid
from typing import Any

import pytest
import time_machine
from django.db import connection
from django.db.models import Exists
from rest_framework.test import APIClient

from pushit.billing.models import MonthlyUsage, Subscription
from pushit.billing.services import posts_this_month
from pushit.core.choices import Platform
from pushit.media.models import VideoAsset
from pushit.posts import services
from pushit.posts.models import Post, PostTarget
from pushit.posts.tasks import delete_unused_videos
from tests.clients import signed_in
from tests.contract import assert_shape
from tests.posts.factories import AccountFactory, VideoAssetFactory
from tests.users.factories import UserFactory

NOW = dt.datetime(2026, 12, 3, 9, 0, tzinfo=dt.UTC)
TOMORROW = NOW + dt.timedelta(days=1)

pytestmark = [pytest.mark.django_db, pytest.mark.usefixtures("frozen")]


@pytest.fixture
def video(user) -> VideoAsset:
    return VideoAssetFactory(user=user)


@pytest.fixture
def youtube(user):
    return AccountFactory(user=user, platform=Platform.YOUTUBE)


def draft_of(video: VideoAsset | None, **changes: Any) -> dict:
    """A draft as the app sends it (draftToJson in lib/data/remote)."""
    return {
        "video_id": video and str(video.pk),
        "title": "",
        "caption": "First light.",
        "platforms": ["youtube"],
        "copies": [],
        "cover_at_ms": 0,
        "tiktok": {
            "privacy": None,
            "allow_comments": False,
            "allow_duet": False,
            "allow_stitch": False,
            "is_commercial": False,
        },
        "schedule": None,
        **changes,
    }


def to_youtube_and_tiktok(user, video: VideoAsset) -> dict:
    """Scheduled for tomorrow, like the examples."""
    AccountFactory(user=user, platform=Platform.TIKTOK)
    draft = draft_of(video, platforms=["youtube", "tiktok"], schedule=at(TOMORROW))
    draft["tiktok"]["privacy"] = "everyone"
    return draft


def at(when: dt.datetime) -> dict:
    return {"same_time": when.isoformat()}


def schedule(client: APIClient, draft: dict, *, key: str | None = None, **body: Any):
    return client.post(
        "/api/v1/posts",
        {"draft": draft, **body},
        format="json",
        headers={"Idempotency-Key": key or str(uuid.uuid4())},
    )


def save(client: APIClient, draft: dict, *, key: str | None = None):
    headers = {} if key is None else {"Idempotency-Key": key}
    return client.post("/api/v1/drafts", draft, format="json", headers=headers)


def scheduled_post(client: APIClient, video: VideoAsset) -> str:
    response = schedule(client, draft_of(video, schedule=at(TOMORROW)))
    assert response.status_code == 201, response.json()
    return response.json()["id"]


def code_of(response) -> tuple[int, str]:
    return response.status_code, response.json()["error"]["code"]


class TestDrafts:
    def test_save_gives_the_example_shape(self, client, video, youtube) -> None:
        response = save(client, draft_of(video))

        assert response.status_code == 201, response.json()
        assert_shape(response.json(), "drafts_save.json")
        post = response.json()
        assert post["is_draft"] is True
        assert post["video"]["id"] == str(video.pk)
        (target,) = post["targets"]
        assert target["account_id"] == str(youtube.pk)
        assert (target["scheduled_at"], target["status"]) == (None, "scheduled")

    def test_keeps_everything_the_composer_set(self, client, video) -> None:
        tiktok = {
            "privacy": "friends",
            "allow_comments": True,
            "allow_duet": False,
            "allow_stitch": True,
            "is_commercial": False,
        }
        copies = [
            {"platform": "youtube", "title": None, "text": "On YouTube"},
            {"platform": "tiktok", "title": None, "text": "On TikTok "},
        ]
        draft = draft_of(
            video,
            title="Studio tour",
            caption="  Spaces stay.\n",
            platforms=["tiktok", "youtube"],
            copies=copies,
            cover_at_ms=1500,
            tiktok=tiktok,
            schedule={
                "per_platform": {
                    "youtube": "2026-12-04T08:00:00Z",
                    "tiktok": "2026-12-05T08:00:00Z",
                }
            },
        )

        post = save(client, draft).json()

        assert (post["title"], post["caption"]) == ("Studio tour", "  Spaces stay.\n")
        assert (post["copies"], post["cover_at_ms"]) == (copies, 1500)
        assert post["tiktok"] == tiktok
        assert [(t["platform"], t["scheduled_at"]) for t in post["targets"]] == [
            ("youtube", "2026-12-04T08:00:00Z"),
            ("tiktok", "2026-12-05T08:00:00Z"),
        ]
        assert client.get(f"/api/v1/posts/{post['id']}").json() == post

    def test_a_post_has_a_title_whatever_its_platforms(self, client, video) -> None:
        draft = draft_of(video, title="Desk setup", platforms=["tiktok"])

        assert save(client, draft).json()["title"] == "Desk setup"

    def test_an_older_app_names_the_post_in_youtubes_copy(self, client, video) -> None:
        """The 0.3.5 app sends no title: YouTube's copy held it."""
        draft = draft_of(
            video,
            copies=[{"platform": "youtube", "title": " Tour ", "text": "On YouTube"}],
        )
        del draft["title"]

        post = save(client, draft).json()

        assert post["title"] == "Tour"
        assert post["copies"] == [
            {"platform": "youtube", "title": None, "text": "On YouTube"}
        ]

    def test_the_title_wins_over_a_title_left_in_a_copy(self, client, video) -> None:
        draft = draft_of(
            video,
            title="New",
            copies=[{"platform": "youtube", "title": "Old", "text": "On YouTube"}],
        )

        post = save(client, draft).json()

        assert post["title"] == "New"
        assert post["copies"][0]["title"] is None

    def test_tiktok_is_null_when_it_is_not_a_target(self, client, video) -> None:
        assert save(client, draft_of(video)).json()["tiktok"] is None

    def test_put_replaces_the_draft(self, client, video) -> None:
        first = save(client, draft_of(video)).json()
        changed = draft_of(video, caption="Second", platforms=["x", "bluesky"])

        with time_machine.travel(NOW + dt.timedelta(hours=1), tick=False):
            response = client.put(
                f"/api/v1/drafts/{first['id']}", changed, format="json"
            )

        assert response.status_code == 200
        post = response.json()
        assert (post["id"], post["created_at"]) == (first["id"], first["created_at"])
        assert post["updated_at"] != first["updated_at"]
        assert post["caption"] == "Second"
        assert [t["platform"] for t in post["targets"]] == ["bluesky", "x"]

    def test_without_a_video_is_refused(self, client) -> None:
        assert code_of(save(client, draft_of(None))) == (400, "validation")

    def test_a_video_of_someone_else_is_not_found(self, client) -> None:
        response = save(client, draft_of(VideoAssetFactory()))

        assert code_of(response) == (404, "not_found")

    @pytest.mark.parametrize(
        "change",
        [
            {"platforms": ["myspace"]},
            {"cover_at_ms": -1},
            {"caption": None},
            {"title": None},
            {"title": "x" * 101},
            {"copies": [{"platform": "youtube"}]},
            {"tiktok": {"privacy": "nobody"}},
            {"schedule": {}},
            {"schedule": {"per_platform": {"myspace": "2026-12-04T08:00:00Z"}}},
            {"schedule": {"same_time": "2026-12-04T08:00:00Z", "per_platform": {}}},
        ],
    )
    def test_a_malformed_draft_is_refused(self, client, video, change: dict) -> None:
        assert code_of(save(client, draft_of(video, **change))) == (400, "validation")
        assert not Post.objects.exists()

    def test_delete(self, client, video) -> None:
        post_id = save(client, draft_of(video)).json()["id"]

        assert client.delete(f"/api/v1/drafts/{post_id}").status_code == 204

        assert client.get(f"/api/v1/posts/{post_id}").status_code == 404

    def test_a_scheduled_post_is_not_a_draft(self, client, video, youtube) -> None:
        path = f"/api/v1/drafts/{scheduled_post(client, video)}"

        assert code_of(client.put(path, draft_of(video), format="json")) == (
            400,
            "validation",
        )
        assert code_of(client.delete(path)) == (400, "validation")


class TestList:
    def test_gives_every_post_newest_first(self, client, video) -> None:
        older = save(client, draft_of(video)).json()
        with time_machine.travel(NOW + dt.timedelta(hours=1), tick=False):
            newer = save(client, draft_of(video)).json()
        other = UserFactory()
        save(signed_in(other), draft_of(VideoAssetFactory(user=other)))

        response = client.get("/api/v1/posts")

        assert response.status_code == 200
        assert_shape(response.json(), "posts_list.json")
        assert response.json()["ids"] == [newer["id"], older["id"]]
        assert response.json()["posts"] == [newer, older]

    def test_updated_since_gives_only_the_changed_posts(self, client, video) -> None:
        first = save(client, draft_of(video)).json()
        later = NOW + dt.timedelta(minutes=5)
        with time_machine.travel(later, tick=False):
            as_of = client.get("/api/v1/posts").json()["as_of"]
            second = save(client, draft_of(video)).json()

            answer = client.get("/api/v1/posts", {"updated_since": as_of}).json()

        assert dt.datetime.fromisoformat(as_of) == later
        assert answer["ids"] == [second["id"], first["id"]]
        assert answer["posts"] == [second]

    @pytest.mark.parametrize(("seconds", "count"), [(9, 1), (11, 0)])
    def test_looks_10_seconds_further_back(
        self, client, video, seconds: int, count: int
    ) -> None:
        save(client, draft_of(video))
        since = (NOW + dt.timedelta(seconds=seconds)).isoformat()

        answer = client.get("/api/v1/posts", {"updated_since": since}).json()

        assert len(answer["posts"]) == count

    def test_a_malformed_time_is_refused(self, client) -> None:
        response = client.get("/api/v1/posts", {"updated_since": "yesterday"})

        assert code_of(response) == (400, "validation")

    def test_the_number_of_queries_does_not_grow(
        self, client, video, django_assert_num_queries
    ) -> None:
        for _ in range(5):
            save(client, draft_of(video, platforms=["youtube", "x"]))

        # The ids, the changed posts with their videos, and their targets.
        with django_assert_num_queries(3):
            client.get("/api/v1/posts")

    def test_disconnecting_an_account_changes_its_posts(
        self, client, video, youtube
    ) -> None:
        save(client, draft_of(video))
        later = NOW + dt.timedelta(minutes=5)

        with time_machine.travel(later, tick=False):
            youtube.delete()
            since = {"updated_since": later.isoformat()}
            (post,) = client.get("/api/v1/posts", since).json()["posts"]

        assert post["targets"][0]["account_id"] is None


class TestSchedule:
    def test_gives_the_example_shape_and_counts_a_video(
        self, client, user, video, youtube
    ) -> None:
        response = schedule(client, to_youtube_and_tiktok(user, video))

        assert response.status_code == 201, response.json()
        assert_shape(response.json(), "posts_schedule.json")
        post = response.json()
        assert post["is_draft"] is False
        target, _ = post["targets"]
        assert target["scheduled_at"] == "2026-12-04T09:00:00Z"
        assert target["account_id"] == str(youtube.pk)
        assert posts_this_month(user) == 1

    def test_replaces_the_draft_under_a_new_id(self, client, video, youtube) -> None:
        draft_id = save(client, draft_of(video)).json()["id"]

        response = schedule(
            client, draft_of(video, schedule=at(TOMORROW)), draft_id=draft_id
        )

        assert response.json()["id"] != draft_id
        assert client.get("/api/v1/posts").json()["ids"] == [response.json()["id"]]

    def test_a_draft_id_that_is_not_a_draft_is_ignored(
        self, client, video, youtube
    ) -> None:
        other = UserFactory()
        foreign = save(signed_in(other), draft_of(VideoAssetFactory(user=other)))
        own_post = scheduled_post(client, video)

        for draft_id in (foreign.json()["id"], own_post, str(uuid.uuid4()), None):
            draft = draft_of(video, schedule=at(TOMORROW))
            assert schedule(client, draft, draft_id=draft_id).status_code == 201

        assert Post.objects.filter(pk=foreign.json()["id"]).exists()
        assert Post.objects.filter(pk=own_post).exists()

    def test_checks_in_the_order_of_the_contract(self, client, user, video) -> None:
        """Each draft has every later problem too: the first one answers."""
        past = at(NOW - dt.timedelta(hours=1))
        MonthlyUsage.objects.create(user=user, month=dt.date(2026, 12, 1), posts=10_000)

        missing = [draft_of(None, schedule=past), draft_of(video)]
        assert {code_of(schedule(client, d)) for d in missing} == {(400, "validation")}
        limited = schedule(client, draft_of(video, schedule=past))
        assert code_of(limited) == (403, "limit_reached")

        MonthlyUsage.objects.update(posts=0)
        not_connected = schedule(client, draft_of(video, schedule=past))
        assert code_of(not_connected) == (400, "validation")
        assert "platforms" in not_connected.json()["error"]["fields"]

        AccountFactory(user=user)
        in_the_past = schedule(client, draft_of(video, schedule=past))
        assert code_of(in_the_past) == (400, "validation")
        assert in_the_past.json()["error"]["fields"] == {"schedule": ["inThePast"]}

        assert posts_this_month(user) == 0
        assert not Post.objects.exists()

    def test_an_expired_account_is_refused(self, client, user, video) -> None:
        AccountFactory(user=user, sign_in_expires_at=NOW)

        response = schedule(client, draft_of(video, schedule=at(TOMORROW)))

        assert response.json()["error"]["fields"] == {"platforms": ["notConnected"]}

    def test_a_text_too_long_for_a_platform_is_refused(
        self, client, user, video
    ) -> None:
        AccountFactory(user=user, platform=Platform.BLUESKY)
        draft = draft_of(video, platforms=["bluesky"], schedule=at(TOMORROW))
        draft["caption"] = "a" * 301

        refused = schedule(client, draft)
        assert refused.json()["error"]["fields"] == {"platforms": ["captionTooLong"]}

        draft["copies"] = [{"platform": "bluesky", "title": None, "text": "Short"}]
        assert schedule(client, draft).status_code == 201

    def test_x_needs_a_paid_plan(self, client, user, video) -> None:
        AccountFactory(user=user, platform=Platform.X)
        draft = draft_of(video, platforms=["x"], schedule=at(TOMORROW))
        refused = schedule(client, draft)
        assert refused.json()["error"]["fields"] == {"platforms": ["paidPlanRequired"]}

        Subscription.objects.update_or_create(user=user, defaults={"tier": "pro"})

        assert schedule(client, draft).status_code == 201


class TestIdempotency:
    @pytest.mark.parametrize(
        ("key", "code"),
        [(None, "required"), ("  ", "required"), ("k" * 256, "max_length")],
    )
    def test_the_key_is_required_and_short(
        self, client, video, youtube, key: str | None, code: str
    ) -> None:
        body = {"draft": draft_of(video, schedule=at(TOMORROW))}
        headers = {} if key is None else {"Idempotency-Key": key}

        response = client.post("/api/v1/posts", body, format="json", headers=headers)

        assert code_of(response) == (400, "validation")
        assert response.json()["error"]["fields"] == {"Idempotency-Key": [code]}

    def test_the_same_key_gives_the_first_result(
        self, client, user, video, youtube
    ) -> None:
        draft = draft_of(video, schedule=at(TOMORROW))
        first = schedule(client, draft, key="k1")
        # At the limit: the repeated request must still get its answer.
        MonthlyUsage.objects.update(posts=10_000)

        second = schedule(client, draft, key="k1")

        assert (second.status_code, second.json()) == (201, first.json())
        assert Post.objects.count() == 1
        assert posts_this_month(user) == 10_000

    def test_the_same_key_deletes_a_draft_saved_since(
        self, client, video, youtube
    ) -> None:
        """The first answer was lost, and the app saved the draft before it
        tried again."""
        draft = draft_of(video, schedule=at(TOMORROW))
        first = schedule(client, draft, key="k1").json()
        draft_id = save(client, draft).json()["id"]

        second = schedule(client, draft, key="k1", draft_id=draft_id)

        assert second.json()["id"] == first["id"]
        assert [str(post.pk) for post in Post.objects.all()] == [first["id"]]

    def test_the_same_key_saves_into_the_same_draft(self, client, video) -> None:
        """The answer to the first save was lost, and the text changed since."""
        first = save(client, draft_of(video), key="d1").json()

        second = save(client, draft_of(video, caption="Later."), key="d1")

        assert (second.status_code, second.json()["id"]) == (201, first["id"])
        assert Post.objects.get().caption == "Later."

    def test_drafts_without_a_key_or_with_another_are_new(self, client, video) -> None:
        """Without one, as the 0.3.11 app sends it."""
        for key in (None, None, "", "d1", "d2"):
            assert save(client, draft_of(video), key=key).status_code == 201

        assert Post.objects.count() == 5

    def test_a_draft_s_key_stays_with_its_user(self, client, video) -> None:
        save(client, draft_of(video), key="d1")
        other = UserFactory()

        response = save(
            signed_in(other), draft_of(VideoAssetFactory(user=other)), key="d1"
        )

        assert response.status_code == 201
        assert Post.objects.count() == 2

    def test_a_draft_s_key_is_short(self, client, video) -> None:
        response = save(client, draft_of(video), key="k" * 256)

        assert code_of(response) == (400, "validation")
        fields = response.json()["error"]["fields"]
        assert fields == {"Idempotency-Key": ["max_length"]}

    def test_a_refused_request_is_not_remembered(self, client, user, video) -> None:
        draft = draft_of(video, schedule=at(TOMORROW))
        assert schedule(client, draft, key="k1").status_code == 400

        AccountFactory(user=user)

        assert schedule(client, draft, key="k1").status_code == 201

    def test_after_24_hours_the_key_is_free(self, client, video, youtube) -> None:
        draft = draft_of(video, schedule=at(NOW + dt.timedelta(days=9)))
        first = schedule(client, draft, key="k1").json()

        with time_machine.travel(NOW + dt.timedelta(hours=24, seconds=1), tick=False):
            second = schedule(client, draft, key="k1").json()

        assert first["id"] != second["id"]

    def test_another_user_can_have_the_same_key(self, client, video, youtube) -> None:
        other = UserFactory()
        AccountFactory(user=other)
        first = schedule(client, draft_of(video, schedule=at(TOMORROW)), key="k1")

        second = schedule(
            signed_in(other),
            draft_of(VideoAssetFactory(user=other), schedule=at(TOMORROW)),
            key="k1",
        )

        assert second.status_code == 201
        assert second.json()["id"] != first.json()["id"]


@pytest.mark.django_db(transaction=True)
def test_two_requests_at_once_with_one_key_make_one_post() -> None:
    user = UserFactory()
    AccountFactory(user=user)
    draft = draft_of(VideoAssetFactory(user=user), schedule=at(TOMORROW))
    start_together = threading.Barrier(4)
    answers = []

    def send() -> None:
        start_together.wait()
        answers.append(schedule(signed_in(user), draft, key="k1"))
        connection.close()

    threads = [threading.Thread(target=send) for _ in range(4)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()

    assert [answer.status_code for answer in answers] == [201] * 4
    assert len({answer.json()["id"] for answer in answers}) == 1
    assert Post.objects.count() == 1
    assert posts_this_month(user) == 1


class TestReschedule:
    def test_moves_every_platform(self, client, user, video, youtube) -> None:
        post_id = schedule(client, to_youtube_and_tiktok(user, video)).json()["id"]
        moved = {
            "per_platform": {
                "youtube": "2026-12-06T08:00:00Z",
                "tiktok": "2026-12-07T08:00:00Z",
            }
        }

        response = client.put(f"/api/v1/posts/{post_id}/schedule", moved, format="json")

        assert response.status_code == 200
        assert_shape(response.json(), "posts_reschedule.json")
        assert {
            t["platform"]: t["scheduled_at"] for t in response.json()["targets"]
        } == moved["per_platform"]

    def test_a_time_in_the_past_is_refused(self, client, video, youtube) -> None:
        path = f"/api/v1/posts/{scheduled_post(client, video)}/schedule"

        response = client.put(path, at(NOW), format="json")

        assert code_of(response) == (400, "validation")

    def test_refused_once_publishing_started(self, client, video, youtube) -> None:
        post_id = scheduled_post(client, video)
        PostTarget.objects.update(status="uploading")

        response = client.put(
            f"/api/v1/posts/{post_id}/schedule", at(TOMORROW), format="json"
        )

        assert code_of(response) == (400, "validation")


class TestCancel:
    def test_deletes_the_post_and_gives_the_video_back(
        self, client, user, video, youtube
    ) -> None:
        post_id = scheduled_post(client, video)

        assert client.post(f"/api/v1/posts/{post_id}/cancel").status_code == 204

        assert client.get("/api/v1/posts").json()["ids"] == []
        assert posts_this_month(user) == 0

    def test_refused_once_publishing_started(
        self, client, user, video, youtube
    ) -> None:
        post_id = scheduled_post(client, video)
        PostTarget.objects.update(status="published")

        response = client.post(f"/api/v1/posts/{post_id}/cancel")

        assert code_of(response) == (400, "validation")
        assert posts_this_month(user) == 1

    def test_a_draft_cannot_be_cancelled(self, client, video) -> None:
        post_id = save(client, draft_of(video)).json()["id"]

        response = client.post(f"/api/v1/posts/{post_id}/cancel")

        assert code_of(response) == (400, "validation")


def test_posts_of_someone_else_are_not_found(client, video, youtube) -> None:
    post_id = scheduled_post(client, video)
    draft_id = save(client, draft_of(video)).json()["id"]
    stranger = signed_in(UserFactory())
    draft = draft_of(VideoAssetFactory(), schedule=at(TOMORROW))

    responses = [
        stranger.get(f"/api/v1/posts/{post_id}"),
        stranger.put(f"/api/v1/posts/{post_id}/schedule", at(TOMORROW), format="json"),
        stranger.post(f"/api/v1/posts/{post_id}/cancel"),
        stranger.put(f"/api/v1/drafts/{draft_id}", draft, format="json"),
        stranger.delete(f"/api/v1/drafts/{draft_id}"),
    ]

    assert {code_of(response) for response in responses} == {(404, "not_found")}
    assert Post.objects.count() == 2


class TestUnusedVideos:
    def test_only_old_videos_without_a_post_are_deleted(
        self, client, user, video
    ) -> None:
        save(client, draft_of(video))
        unused, recent = VideoAssetFactory(user=user), VideoAssetFactory(user=user)
        VideoAsset.objects.exclude(pk=recent.pk).update(
            created_at=NOW - dt.timedelta(days=7, seconds=1)
        )

        delete_unused_videos()

        left = set(VideoAsset.objects.values_list("pk", flat=True))
        assert left == {video.pk, recent.pk}
        assert unused.pk not in left

    def test_a_video_taken_during_the_cleanup_stays(
        self, client, video, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        save(client, draft_of(video))
        VideoAsset.objects.update(created_at=NOW - dt.timedelta(days=8))
        # As if the post was saved just after the search: the search misses it.
        monkeypatch.setattr(services, "Exists", lambda _: Exists(Post.objects.none()))

        delete_unused_videos()

        assert VideoAsset.objects.filter(pk=video.pk).exists()

    def test_deleting_the_user_deletes_posts_and_videos(
        self, client, user, video, youtube
    ) -> None:
        scheduled_post(client, video)

        user.delete()

        assert not Post.objects.exists()
        assert not VideoAsset.objects.exists()

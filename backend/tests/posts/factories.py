import datetime as dt

import factory

from pushit.accounts.models import ConnectedAccount
from pushit.core.choices import AccountMode, Platform
from pushit.media.models import VideoAsset
from pushit.posts.models import Post, PostTarget
from tests.users.factories import UserFactory


class VideoAssetFactory(factory.django.DjangoModelFactory):
    class Meta:
        model = VideoAsset

    user = factory.SubFactory(UserFactory)
    file_name = "studio_tour_p2.mp4"
    duration_ms = 60_000
    size_bytes = 74_000_000
    width = 1080
    height = 1920
    storage_key = factory.Sequence(lambda n: f"videos/{n}")


class AccountFactory(factory.django.DjangoModelFactory):
    class Meta:
        model = ConnectedAccount

    user = factory.SubFactory(UserFactory)
    platform = Platform.YOUTUBE
    mode = AccountMode.AUTOMATIC
    handle = "@creator"
    access_token = "access"
    sign_in_expires_at = factory.LazyFunction(
        lambda: dt.datetime.now(dt.UTC) + dt.timedelta(days=60)
    )


class PostFactory(factory.django.DjangoModelFactory):
    """A scheduled post; give it targets with TargetFactory."""

    class Meta:
        model = Post

    user = factory.SubFactory(UserFactory)
    video = factory.SubFactory(VideoAssetFactory, user=factory.SelfAttribute("..user"))
    caption = "Studio tour, part 2\nMore soon."
    copies = factory.LazyFunction(list)
    is_draft = False


class TargetFactory(factory.django.DjangoModelFactory):
    """Due a minute ago, on the post creator's account for its platform."""

    class Meta:
        model = PostTarget

    post = factory.SubFactory(PostFactory)
    platform = Platform.YOUTUBE
    account = factory.LazyAttribute(
        lambda target: AccountFactory(user=target.post.user, platform=target.platform)
    )
    scheduled_at = factory.LazyFunction(
        lambda: dt.datetime.now(dt.UTC) - dt.timedelta(minutes=1)
    )

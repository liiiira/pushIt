import datetime as dt

from rest_framework import serializers

from pushit.accounts.choices import AccountHealth
from pushit.accounts.models import ConnectedAccount
from pushit.accounts.services import health_of
from pushit.core.choices import AccountMode, Platform
from pushit.core.serializers import EnumField
from pushit.platforms.adapter import TikTokCreator
from pushit.platforms.choices import TikTokPrivacy


class AccountSerializer(serializers.ModelSerializer):
    """docs/api/examples/accounts_list.json. Never the tokens (spec R7)."""

    health = serializers.SerializerMethodField()

    class Meta:
        model = ConnectedAccount
        fields = (
            "id",
            "platform",
            "handle",
            "label",
            "account_type",
            "mode",
            "health",
            "sign_in_expires_at",
        )

    def get_health(self, account: ConnectedAccount) -> AccountHealth:
        return health_of(account)


class ConnectSerializer(serializers.Serializer):
    platform = EnumField(Platform)
    mode = EnumField(AccountMode)


class OAuthCompleteSerializer(serializers.Serializer):
    """The one-time result the callback sent back into the app."""

    result = serializers.CharField(max_length=128)


class TikTokCreatorSerializer(serializers.Serializer):
    """docs/api/examples/accounts_tiktok.json."""

    username = serializers.CharField()
    nickname = serializers.CharField()
    privacy_options = serializers.ListField(child=EnumField(TikTokPrivacy))
    comments_off = serializers.BooleanField()
    duet_off = serializers.BooleanField()
    stitch_off = serializers.BooleanField()
    max_duration_ms = serializers.SerializerMethodField()

    def get_max_duration_ms(self, creator: TikTokCreator) -> int | None:
        if creator.max_duration is None:
            return None
        return creator.max_duration // dt.timedelta(milliseconds=1)

from rest_framework import serializers

from pushit.accounts.choices import AccountHealth
from pushit.accounts.models import ConnectedAccount
from pushit.accounts.services import health_of
from pushit.core.choices import AccountMode, Platform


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
    platform = serializers.ChoiceField(choices=Platform.choices)
    mode = serializers.ChoiceField(choices=AccountMode.choices)

    def validate_platform(self, value: str) -> Platform:
        return Platform(value)

    def validate_mode(self, value: str) -> AccountMode:
        return AccountMode(value)


class OAuthCompleteSerializer(serializers.Serializer):
    """The one-time result the callback sent back into the app."""

    result = serializers.CharField(max_length=128)

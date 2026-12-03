from rest_framework import serializers

from pushit.users.models import User


class UserSerializer(serializers.ModelSerializer):
    """docs/api/examples/me.json"""

    class Meta:
        model = User
        fields = ("id", "name", "email", "is_email_verified")


class RegisterSerializer(serializers.Serializer):
    name = serializers.CharField(trim_whitespace=False, allow_blank=True)
    email = serializers.EmailField()
    password = serializers.CharField(write_only=True)
    time_zone = serializers.CharField()
    referral_code = serializers.CharField(max_length=32, allow_blank=True, default="")


class SignInSerializer(serializers.Serializer):
    email = serializers.CharField()
    password = serializers.CharField(write_only=True)


class RefreshSerializer(serializers.Serializer):
    refresh = serializers.CharField()


class SignOutSerializer(RefreshSerializer):
    # This device's push token: it stops getting the creator's pushes.
    fcm_token = serializers.CharField(max_length=512, allow_blank=True, default="")


class TokensSerializer(serializers.Serializer):
    """docs/api/examples/auth_tokens.json"""

    access = serializers.CharField()
    refresh = serializers.CharField()
    user = UserSerializer()


class UpdateMeSerializer(serializers.Serializer):
    time_zone = serializers.CharField(required=False)


class PasswordResetSerializer(serializers.Serializer):
    email = serializers.CharField()


class GoogleSignInSerializer(serializers.Serializer):
    id_token = serializers.CharField()
    time_zone = serializers.CharField()
    # Used only when this sign-in creates the account.
    referral_code = serializers.CharField(max_length=32, allow_blank=True, default="")

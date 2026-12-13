from drf_spectacular.utils import extend_schema
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from pushit.core.serializers import validated
from pushit.users import services
from pushit.users.models import User
from pushit.users.serializers import (
    GoogleSignInSerializer,
    PasswordResetSerializer,
    RegisterSerializer,
    SignInSerializer,
    SignOutSerializer,
    TokensSerializer,
    UpdateMeSerializer,
    UserSerializer,
)


def _signed_in(user: User, status: int = 200) -> Response:
    body = services.tokens_for(user) | {"user": UserSerializer(user).data}
    return Response(body, status=status)


class RegisterView(APIView):
    authentication_classes = ()
    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "auth"

    @extend_schema(request=RegisterSerializer, responses={201: TokensSerializer})
    def post(self, request: Request) -> Response:
        data = validated(RegisterSerializer, request.data)
        return _signed_in(services.register(**data), status=201)


class SignInView(APIView):
    authentication_classes = ()
    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "auth"

    @extend_schema(request=SignInSerializer, responses={200: TokensSerializer})
    def post(self, request: Request) -> Response:
        data = validated(SignInSerializer, request.data)
        return _signed_in(services.authenticate(**data))


class GoogleSignInView(APIView):
    authentication_classes = ()
    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "auth"

    @extend_schema(request=GoogleSignInSerializer, responses={200: TokensSerializer})
    def post(self, request: Request) -> Response:
        data = validated(GoogleSignInSerializer, request.data)
        return _signed_in(services.continue_with_google(**data))


class SignOutView(APIView):
    """The refresh token in the body is the credential: the access token may have
    expired, and refreshing first would rotate the token being signed out."""

    authentication_classes = ()
    permission_classes = (AllowAny,)

    @extend_schema(request=SignOutSerializer, responses={204: None})
    def post(self, request: Request) -> Response:
        data = validated(SignOutSerializer, request.data)
        services.sign_out(**data)
        return Response(status=204)


class MeView(APIView):
    @extend_schema(responses=UserSerializer)
    def get(self, request: Request) -> Response:
        return Response(UserSerializer(request.user).data)

    @extend_schema(request=UpdateMeSerializer, responses=UserSerializer)
    def patch(self, request: Request) -> Response:
        data = validated(UpdateMeSerializer, request.data)
        user = services.update_me(request.user, **data)
        return Response(UserSerializer(user).data)

    @extend_schema(responses={204: None})
    def delete(self, request: Request) -> Response:
        services.delete_account(request.user)
        return Response(status=204)


class ResendVerificationView(APIView):
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "verification"

    @extend_schema(request=None, responses={204: None})
    def post(self, request: Request) -> Response:
        services.resend_verification(request.user)
        return Response(status=204)


class PasswordResetView(APIView):
    authentication_classes = ()
    permission_classes = (AllowAny,)
    throttle_classes = (ScopedRateThrottle,)
    throttle_scope = "auth"

    @extend_schema(request=PasswordResetSerializer, responses={204: None})
    def post(self, request: Request) -> Response:
        data = validated(PasswordResetSerializer, request.data)
        services.request_password_reset(data["email"])
        return Response(status=204)

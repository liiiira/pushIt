import uuid

from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import serializers
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.accounts import services
from pushit.accounts.creator import tiktok_creator
from pushit.accounts.serializers import (
    AccountSerializer,
    ConnectSerializer,
    OAuthCompleteSerializer,
    TikTokCreatorSerializer,
)
from pushit.billing.serializers import UsageSerializer
from pushit.core.serializers import validated

_STARTED = inline_serializer(
    "AuthorizationUrl", fields={"authorization_url": serializers.URLField()}
)


class AccountsView(APIView):
    @extend_schema(responses=AccountSerializer(many=True))
    def get(self, request: Request) -> Response:
        accounts = services.accounts_of(request.user)
        return Response(AccountSerializer(accounts, many=True).data)


class ConnectView(APIView):
    @extend_schema(
        request=ConnectSerializer, responses={200: _STARTED, 201: AccountSerializer}
    )
    def post(self, request: Request) -> Response:
        data = validated(ConnectSerializer, request.data)
        result = services.connect(request.user, **data)
        if isinstance(result, services.Started):
            return Response({"authorization_url": result.authorization_url})
        return Response(AccountSerializer(result).data, status=201)


class ReconnectView(APIView):
    @extend_schema(request=None, responses=_STARTED)
    def post(self, request: Request, account_id: uuid.UUID) -> Response:
        started = services.reconnect(request.user, account_id)
        return Response({"authorization_url": started.authorization_url})


class AccountView(APIView):
    @extend_schema(responses={204: None})
    def delete(self, request: Request, account_id: uuid.UUID) -> Response:
        services.disconnect(request.user, account_id)
        return Response(status=204)


class TikTokCreatorView(APIView):
    @extend_schema(responses=TikTokCreatorSerializer)
    def get(self, request: Request, account_id: uuid.UUID) -> Response:
        creator = tiktok_creator(request.user, account_id)
        return Response(TikTokCreatorSerializer(creator).data)


class OAuthCompleteView(APIView):
    @extend_schema(request=OAuthCompleteSerializer, responses=AccountSerializer)
    def post(self, request: Request) -> Response:
        data = validated(OAuthCompleteSerializer, request.data)
        account = services.finish(request.user, data["result"])
        return Response(AccountSerializer(account).data)


# docs/API.md §4.3, served here: it counts the accounts, which billing, a
# layer below, cannot read.
class UsageView(APIView):
    @extend_schema(responses=UsageSerializer)
    def get(self, request: Request) -> Response:
        return Response(UsageSerializer(services.usage_of(request.user)).data)

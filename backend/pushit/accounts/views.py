import uuid

from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import serializers
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.accounts import connect as accounts
from pushit.accounts.serializers import (
    AccountSerializer,
    ConnectSerializer,
    OAuthCompleteSerializer,
)

_STARTED = inline_serializer(
    "AuthorizationUrl", fields={"authorization_url": serializers.URLField()}
)


class AccountsView(APIView):
    @extend_schema(responses=AccountSerializer(many=True))
    def get(self, request: Request) -> Response:
        accounts_of_user = request.user.connected_accounts.order_by("created_at")
        return Response(AccountSerializer(accounts_of_user, many=True).data)


class ConnectView(APIView):
    @extend_schema(
        request=ConnectSerializer, responses={200: _STARTED, 201: AccountSerializer}
    )
    def post(self, request: Request) -> Response:
        data = ConnectSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        result = accounts.connect(request.user, **data.validated_data)
        if isinstance(result, accounts.Started):
            return Response({"authorization_url": result.authorization_url})
        return Response(AccountSerializer(result).data, status=201)


class ReconnectView(APIView):
    @extend_schema(request=None, responses=_STARTED)
    def post(self, request: Request, account_id: uuid.UUID) -> Response:
        started = accounts.reconnect(request.user, account_id)
        return Response({"authorization_url": started.authorization_url})


class AccountView(APIView):
    @extend_schema(responses={204: None})
    def delete(self, request: Request, account_id: uuid.UUID) -> Response:
        accounts.disconnect(request.user, account_id)
        return Response(status=204)


class OAuthCompleteView(APIView):
    @extend_schema(request=OAuthCompleteSerializer, responses=AccountSerializer)
    def post(self, request: Request) -> Response:
        data = OAuthCompleteSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        account = accounts.finish(request.user, data.validated_data["result"])
        return Response(AccountSerializer(account).data)

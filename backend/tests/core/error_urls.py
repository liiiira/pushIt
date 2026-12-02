"""Throwaway views that raise each kind of error, for test_errors.py."""

from django.http import Http404
from django.urls import path
from rest_framework import serializers
from rest_framework.authentication import BasicAuthentication
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.core.errors import LimitReached, NotFound, ValidationFailed


class _Raise(APIView):
    authentication_classes = ()
    permission_classes = (AllowAny,)
    error: Exception = RuntimeError("unset")

    def get(self, request: Request) -> Response:
        raise self.error


class _Shape(serializers.Serializer):
    email = serializers.EmailField()


class _Validate(APIView):
    authentication_classes = ()
    permission_classes = (AllowAny,)

    def post(self, request: Request) -> Response:
        _Shape(data=request.data).is_valid(raise_exception=True)
        return Response({})


class _Private(APIView):
    authentication_classes = (BasicAuthentication,)
    permission_classes = (IsAuthenticated,)

    def get(self, request: Request) -> Response:
        return Response({})


urlpatterns = [
    path("not-found", _Raise.as_view(error=NotFound("no such post"))),
    path("limit", _Raise.as_view(error=LimitReached("10 of 10 videos"))),
    path(
        "invalid",
        _Raise.as_view(error=ValidationFailed("bad", fields={"caption": ["empty"]})),
    ),
    path("http404", _Raise.as_view(error=Http404())),
    path("crash", _Raise.as_view(error=RuntimeError("boom"))),
    path("validate", _Validate.as_view()),
    path("private", _Private.as_view()),
]

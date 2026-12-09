import uuid

from drf_spectacular.utils import extend_schema
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.media import services
from pushit.media.serializers import (
    PartNumbersSerializer,
    PartUrlsSerializer,
    StartUploadSerializer,
    UploadProgressSerializer,
    UploadSerializer,
    VideoAssetSerializer,
)


class UploadsView(APIView):
    @extend_schema(request=StartUploadSerializer, responses={201: UploadSerializer})
    def post(self, request: Request) -> Response:
        data = StartUploadSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        upload = services.start_upload(request.user, **data.validated_data)
        return Response(UploadSerializer(upload).data, status=201)


class UploadView(APIView):
    @extend_schema(responses=UploadProgressSerializer)
    def get(self, request: Request, upload_id: uuid.UUID) -> Response:
        upload = services.get_upload(request.user, upload_id)
        parts = services.stored_parts(upload)
        body = UploadProgressSerializer(upload, context={"stored_parts": parts})
        return Response(body.data)

    @extend_schema(responses={204: None})
    def delete(self, request: Request, upload_id: uuid.UUID) -> Response:
        services.cancel_upload(request.user, upload_id)
        return Response(status=204)


class UploadPartsView(APIView):
    @extend_schema(request=PartNumbersSerializer, responses=PartUrlsSerializer)
    def post(self, request: Request, upload_id: uuid.UUID) -> Response:
        data = PartNumbersSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        parts = services.part_urls(request.user, upload_id, **data.validated_data)
        return Response(PartUrlsSerializer({"parts": parts}).data)


class UploadCompleteView(APIView):
    @extend_schema(request=None, responses={201: VideoAssetSerializer})
    def post(self, request: Request, upload_id: uuid.UUID) -> Response:
        video = services.complete_upload(request.user, upload_id)
        return Response(VideoAssetSerializer(video).data, status=201)

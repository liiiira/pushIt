from drf_spectacular.utils import extend_schema
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from pushit.captions.serializers import SuggestionSerializer, SuggestRequestSerializer
from pushit.captions.services import suggest
from pushit.core.serializers import validated


class SuggestionsView(APIView):
    @extend_schema(
        operation_id="captions_suggestions",
        request=SuggestRequestSerializer,
        responses=SuggestionSerializer(many=True),
    )
    def post(self, request: Request) -> Response:
        data = validated(SuggestRequestSerializer, request.data)
        suggestions = suggest(
            request.user,
            data["caption"],
            data["platforms"],
        )
        return Response(SuggestionSerializer(suggestions, many=True).data)

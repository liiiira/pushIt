"""docs/API.md §4.7: caption suggestions."""

from django.urls import path

from pushit.captions.views import SuggestionsView

urlpatterns = [
    path("captions/suggestions", SuggestionsView.as_view(), name="caption-suggestions"),
]

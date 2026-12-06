from django.urls import path

from pushit.captions.views import SuggestionsView

urlpatterns = [
    path("captions/suggestions", SuggestionsView.as_view(), name="caption-suggestions"),
]

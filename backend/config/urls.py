from django.contrib import admin
from django.urls import include, path

urlpatterns = [
    path("admin/", admin.site.urls),
    path("api/v1/", include("pushit.core.urls")),
    path("api/v1/", include("pushit.users.urls")),
    path("api/v1/", include("pushit.accounts.urls")),
    path("api/v1/", include("pushit.billing.urls")),
    path("api/v1/", include("pushit.activity.urls")),
    path("api/v1/", include("pushit.media.urls")),
    path("api/v1/", include("pushit.posts.urls")),
    path("api/v1/", include("pushit.publishing.urls")),
    path("api/v1/", include("pushit.captions.urls")),
    path("", include("pushit.users.page_urls")),
    path("", include("pushit.accounts.page_urls")),
]

handler404 = "pushit.core.views.not_found_view"
handler500 = "pushit.core.views.server_error_view"

from django.contrib import admin
from django.urls import include, path

urlpatterns = [
    path("admin/", admin.site.urls),
    path("api/v1/", include("pushit.core.urls")),
    path("api/v1/", include("pushit.users.urls")),
]

handler404 = "pushit.core.views.not_found_view"
handler500 = "pushit.core.views.server_error_view"

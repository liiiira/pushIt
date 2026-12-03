from django.apps import AppConfig


class MediaConfig(AppConfig):
    name = "pushit.media"
    label = "media"

    def ready(self) -> None:
        from pushit.media import signals  # noqa: F401, PLC0415 - registers receivers

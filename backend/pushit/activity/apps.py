from django.apps import AppConfig


class ActivityConfig(AppConfig):
    name = "pushit.activity"
    label = "activity"

    def ready(self) -> None:
        from pushit.activity import signals  # noqa: F401, PLC0415 - registers receivers

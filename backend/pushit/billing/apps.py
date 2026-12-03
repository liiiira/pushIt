from django.apps import AppConfig


class BillingConfig(AppConfig):
    name = "pushit.billing"
    label = "billing"

    def ready(self) -> None:
        from pushit.billing import signals  # noqa: F401, PLC0415 - registers receivers

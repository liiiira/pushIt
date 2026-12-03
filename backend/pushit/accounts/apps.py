from django.apps import AppConfig


class AccountsConfig(AppConfig):
    name = "pushit.accounts"
    label = "accounts"

    def ready(self) -> None:
        from pushit.accounts import signals  # noqa: F401, PLC0415 - registers receivers

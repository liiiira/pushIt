from django.apps import AppConfig


class PostsConfig(AppConfig):
    name = "pushit.posts"
    label = "posts"

    def ready(self) -> None:
        from pushit.posts import signals  # noqa: F401, PLC0415 - registers receivers

"""URL converters: a path that names something else is simply not found."""

from pushit.core.choices import Platform


class PlatformConverter:
    """<platform:name>: one of Platform's values, handed to the view as its
    member."""

    regex = f"(?:{'|'.join(Platform.values)})"

    def to_python(self, value: str) -> Platform:
        return Platform(value)

    def to_url(self, value: Platform | str) -> str:
        return str(value)

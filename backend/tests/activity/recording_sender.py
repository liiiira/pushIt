from typing import ClassVar


class RecordingSender:
    """A push sender for tests: keeps what would have been sent."""

    sent: ClassVar[list[tuple[str, dict[str, str]]]] = []

    def send(self, token: str, data: dict[str, str]) -> None:
        RecordingSender.sent.append((token, data))

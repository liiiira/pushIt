from pushit.platforms import sandbox


def kill(*tokens: str) -> None:
    """The sandbox refuses these tokens from now on, as a platform does once
    the creator takes pushIt's access away. Each test starts with none."""
    sandbox._redis().sadd(sandbox.DEAD_TOKENS_KEY, *tokens)

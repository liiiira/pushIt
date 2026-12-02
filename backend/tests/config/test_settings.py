from config.settings import base


def test_every_worker_shares_one_cache() -> None:
    """Rate limits are counted in the cache, so it must not live in one process."""
    assert (
        base.CACHES["default"]["BACKEND"]
        == "django.core.cache.backends.redis.RedisCache"
    )

import json
import redis.asyncio as redis
from .config import settings
from .logging_config import get_logger

logger = get_logger("cache")

redis_client: redis.Redis | None = None


async def connect_redis():
    global redis_client
    try:
        redis_client = redis.from_url(settings.REDIS_URL, decode_responses=True)
        await redis_client.ping()
        logger.info("Redis connection established")
    except Exception as exc:
        logger.warning("Redis unavailable, caching disabled", extra={
            "error_detail": str(exc),
        })
        redis_client = None


async def close_redis():
    global redis_client
    if redis_client:
        await redis_client.close()
        logger.info("Redis connection closed")


async def cache_get(key: str) -> dict | None:
    if not redis_client:
        return None
    try:
        data = await redis_client.get(key)
        if data:
            logger.debug("Cache hit", extra={"cache_hit": True})
            return json.loads(data)
        logger.debug("Cache miss", extra={"cache_hit": False})
        return None
    except Exception as exc:
        logger.warning("Cache get failed", extra={"error_detail": str(exc)})
        return None


async def cache_set(key: str, value: dict, ttl: int = 3600):
    if not redis_client:
        return
    try:
        await redis_client.set(key, json.dumps(value, default=str), ex=ttl)
    except Exception as exc:
        logger.warning("Cache set failed", extra={"error_detail": str(exc)})


async def cache_delete(key: str):
    if not redis_client:
        return
    try:
        await redis_client.delete(key)
    except Exception as exc:
        logger.warning("Cache delete failed", extra={"error_detail": str(exc)})

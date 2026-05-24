from motor.motor_asyncio import AsyncIOMotorClient
from .config import settings
from .logging_config import get_logger

logger = get_logger("database")

client: AsyncIOMotorClient | None = None
db = None


async def connect_db():
    global client, db
    logger.info("Connecting to MongoDB", extra={"db_operation": "connect"})
    try:
        client = AsyncIOMotorClient(settings.MONGODB_URI)
        db = client[settings.MONGODB_DB_NAME]
        await client.admin.command("ping")
        logger.info("MongoDB connection established", extra={"db_operation": "connect"})
    except Exception as exc:
        logger.error("MongoDB connection failed", extra={
            "db_operation": "connect", "error_detail": str(exc),
        }, exc_info=True)
        raise


async def close_db():
    global client
    if client:
        client.close()
        logger.info("MongoDB connection closed", extra={"db_operation": "disconnect"})


def get_db():
    return db

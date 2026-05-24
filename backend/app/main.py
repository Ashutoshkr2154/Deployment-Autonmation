import asyncio
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from .config import settings
from .logging_config import setup_logging, get_logger
from .database import connect_db, close_db
from .cache import connect_redis, close_redis
from .metrics import flush_metrics
from .middleware import RequestLoggingMiddleware
from .routers import chat, files

setup_logging(settings.LOG_LEVEL)
logger = get_logger("app")

_metrics_task: asyncio.Task | None = None


async def _periodic_flush():
    while True:
        await asyncio.sleep(60)
        await flush_metrics()


@asynccontextmanager
async def lifespan(app: FastAPI):
    global _metrics_task
    logger.info("Application starting", extra={"db": settings.MONGODB_DB_NAME,
                                                 "environment": settings.ENVIRONMENT})
    await connect_db()
    logger.info("MongoDB connected")
    await connect_redis()
    logger.info("Redis connected")
    _metrics_task = asyncio.create_task(_periodic_flush())
    yield
    _metrics_task.cancel()
    await flush_metrics()
    await close_redis()
    await close_db()
    logger.info("Application shut down")


app = FastAPI(
    title="ChatGPT Clone API",
    version="1.0.0",
    lifespan=lifespan,
)

app.add_middleware(RequestLoggingMiddleware)
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.ALLOWED_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(chat.router)
app.include_router(files.router)


@app.get("/api/health")
async def health_check():
    return {"status": "healthy", "environment": settings.ENVIRONMENT}

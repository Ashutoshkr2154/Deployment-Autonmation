"""Publishes custom application metrics to CloudWatch.

When AWS credentials are unavailable (local dev), metrics are silently skipped.
"""
import asyncio
import time
from collections import defaultdict
from datetime import datetime, timezone

import boto3
from botocore.exceptions import NoCredentialsError, ClientError

from .config import settings
from .logging_config import get_logger

logger = get_logger("metrics")

NAMESPACE = "ChatGPTClone"
_buffer: list[dict] = []
_buffer_lock = asyncio.Lock()
_cw_client = None


def _get_client():
    global _cw_client
    if _cw_client is None:
        try:
            _cw_client = boto3.client("cloudwatch", region_name=settings.AWS_REGION)
            _cw_client.list_metrics(Namespace=NAMESPACE, Limit=1)
        except (NoCredentialsError, ClientError):
            logger.info("CloudWatch credentials not found; metrics will be logged locally only")
            _cw_client = "disabled"
    return _cw_client


def _dimension(name: str, value: str) -> dict:
    return {"Name": name, "Value": value}


ENV_DIM = _dimension("Environment", settings.ENVIRONMENT)


async def put_metric(metric_name: str, value: float, unit: str = "Count",
                     dimensions: list[dict] | None = None):
    dims = [ENV_DIM] + (dimensions or [])
    datum = {
        "MetricName": metric_name,
        "Value": value,
        "Unit": unit,
        "Timestamp": datetime.now(timezone.utc),
        "Dimensions": dims,
    }
    async with _buffer_lock:
        _buffer.append(datum)
        if len(_buffer) >= 20:
            await _flush()


async def _flush():
    global _buffer
    if not _buffer:
        return
    batch, _buffer = _buffer[:20], _buffer[20:]
    client = _get_client()
    if client == "disabled":
        return
    try:
        await asyncio.to_thread(
            client.put_metric_data, Namespace=NAMESPACE, MetricData=batch
        )
    except Exception as exc:
        logger.warning("Failed to publish CloudWatch metrics: %s", exc)


async def flush_metrics():
    async with _buffer_lock:
        await _flush()


# ── Convenience helpers ──────────────────────────────────────

async def record_request(method: str, path: str, status_code: int, duration_ms: float):
    dims = [_dimension("Method", method), _dimension("Path", _normalize_path(path))]
    await put_metric("RequestCount", 1, "Count", dims)
    await put_metric("RequestLatency", duration_ms, "Milliseconds", dims)
    if status_code >= 500:
        await put_metric("5xxErrors", 1, "Count", dims)
    elif status_code >= 400:
        await put_metric("4xxErrors", 1, "Count", dims)


async def record_openai_call(model: str, duration_ms: float, prompt_tokens: int,
                             completion_tokens: int, success: bool):
    dims = [_dimension("Model", model)]
    await put_metric("OpenAI_CallCount", 1, "Count", dims)
    await put_metric("OpenAI_Latency", duration_ms, "Milliseconds", dims)
    await put_metric("OpenAI_PromptTokens", prompt_tokens, "Count", dims)
    await put_metric("OpenAI_CompletionTokens", completion_tokens, "Count", dims)
    if not success:
        await put_metric("OpenAI_Errors", 1, "Count", dims)


async def record_file_upload(count: int, total_bytes: int, content_types: list[str]):
    await put_metric("FileUpload_Count", count, "Count")
    await put_metric("FileUpload_TotalBytes", total_bytes, "Bytes")
    for ct in set(content_types):
        await put_metric("FileUpload_ByType", 1, "Count",
                         [_dimension("ContentType", ct)])


async def record_conversation_event(event: str):
    await put_metric("Conversation_Events", 1, "Count",
                     [_dimension("Event", event)])


async def record_cache_event(hit: bool):
    name = "Cache_Hits" if hit else "Cache_Misses"
    await put_metric(name, 1, "Count")


async def record_db_latency(operation: str, duration_ms: float):
    await put_metric("DB_Latency", duration_ms, "Milliseconds",
                     [_dimension("Operation", operation)])


def _normalize_path(path: str) -> str:
    parts = path.rstrip("/").split("/")
    normalized = []
    for p in parts:
        if len(p) == 24 or (len(p) > 8 and p.replace("-", "").isalnum()):
            normalized.append("{id}")
        else:
            normalized.append(p)
    return "/".join(normalized) or "/"

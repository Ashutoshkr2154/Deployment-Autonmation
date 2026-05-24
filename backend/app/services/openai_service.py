import time

from openai import AsyncOpenAI
from ..config import settings
from ..utils.file_processor import is_image, encode_image_to_base64, get_file_text
from ..logging_config import get_logger
from ..metrics import record_openai_call

logger = get_logger("openai")
client = AsyncOpenAI(api_key=settings.OPENAI_API_KEY)

MODEL = "gpt-4o"

SYSTEM_PROMPT = (
    "You are a helpful AI assistant. You can analyze text, images, PDFs, "
    "Word documents, and Excel files. Provide clear, detailed, and well-formatted answers. "
    "When analyzing files, reference specific content from them."
)


def _build_messages_for_api(messages: list[dict]) -> list[dict]:
    """Convert stored messages into OpenAI API format, embedding file content inline."""
    api_messages = [{"role": "system", "content": SYSTEM_PROMPT}]

    for msg in messages:
        if msg["role"] == "assistant":
            api_messages.append({"role": "assistant", "content": msg["content"]})
            continue

        content_parts: list[dict] = []

        if msg.get("content"):
            content_parts.append({"type": "text", "text": msg["content"]})

        for f in msg.get("files", []):
            file_bytes = f.get("_bytes")
            if not file_bytes:
                continue

            if is_image(f["content_type"]):
                b64 = encode_image_to_base64(file_bytes)
                mime = f["content_type"]
                content_parts.append({
                    "type": "image_url",
                    "image_url": {"url": f"data:{mime};base64,{b64}", "detail": "auto"},
                })
            else:
                text = get_file_text(file_bytes, f["content_type"], f["original_name"])
                if text:
                    content_parts.append({
                        "type": "text",
                        "text": f"[File: {f['original_name']}]\n{text}",
                    })

        api_messages.append({"role": "user", "content": content_parts or msg.get("content", "")})

    return api_messages


async def get_chat_response(messages: list[dict], file_data: list[dict] | None = None) -> str:
    """Send conversation to OpenAI and return the assistant's reply.

    file_data: list of dicts with keys _bytes, content_type, original_name
    attached to the *last* user message.
    """
    if file_data:
        last_user = messages[-1]
        last_user.setdefault("files", [])
        for fd in file_data:
            last_user["files"].append(fd)

    api_messages = _build_messages_for_api(messages)

    logger.info("Calling OpenAI API", extra={
        "openai_model": MODEL,
        "message_count": len(api_messages),
    })

    t0 = time.perf_counter()
    success = True
    prompt_tokens = 0
    completion_tokens = 0

    try:
        response = await client.chat.completions.create(
            model=MODEL,
            messages=api_messages,
            max_tokens=4096,
            temperature=0.7,
        )

        usage = response.usage
        if usage:
            prompt_tokens = usage.prompt_tokens
            completion_tokens = usage.completion_tokens

        reply = response.choices[0].message.content or ""

    except Exception as exc:
        success = False
        duration_ms = (time.perf_counter() - t0) * 1000
        await record_openai_call(MODEL, duration_ms, 0, 0, False)
        logger.error("OpenAI API call failed", extra={
            "openai_model": MODEL,
            "openai_duration_ms": round(duration_ms, 2),
            "error_detail": str(exc),
        }, exc_info=True)
        raise

    duration_ms = (time.perf_counter() - t0) * 1000
    await record_openai_call(MODEL, duration_ms, prompt_tokens, completion_tokens, True)

    logger.info("OpenAI API response received", extra={
        "openai_model": MODEL,
        "openai_tokens": prompt_tokens + completion_tokens,
        "openai_duration_ms": round(duration_ms, 2),
    })

    return reply

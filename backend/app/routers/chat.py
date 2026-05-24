import os
import time
import uuid
from datetime import datetime

from fastapi import APIRouter, UploadFile, File, Form, HTTPException
from bson import ObjectId

from ..database import get_db
from ..cache import cache_get, cache_set, cache_delete
from ..config import settings
from ..services.openai_service import get_chat_response
from ..models.conversation import ConversationSummary
from ..logging_config import get_logger
from ..metrics import (
    record_file_upload, record_conversation_event,
    record_cache_event, record_db_latency,
)

logger = get_logger("chat")
router = APIRouter(prefix="/api/chat", tags=["chat"])

UPLOAD_DIR = settings.UPLOAD_DIR
os.makedirs(UPLOAD_DIR, exist_ok=True)


def _serialize_conversation(conv: dict) -> dict:
    conv["id"] = str(conv.pop("_id"))
    return conv


@router.get("/conversations", response_model=list[ConversationSummary])
async def list_conversations():
    db = get_db()
    t0 = time.perf_counter()
    cursor = db.conversations.find({}, {
        "title": 1, "created_at": 1, "updated_at": 1, "messages": 1,
    }).sort("updated_at", -1)

    results = []
    async for doc in cursor:
        results.append(ConversationSummary(
            id=str(doc["_id"]),
            title=doc.get("title", "New Chat"),
            created_at=doc.get("created_at", datetime.utcnow()),
            updated_at=doc.get("updated_at", datetime.utcnow()),
            message_count=len(doc.get("messages", [])),
        ))

    db_ms = (time.perf_counter() - t0) * 1000
    await record_db_latency("list_conversations", db_ms)
    logger.info("Listed conversations", extra={
        "db_operation": "list_conversations",
        "db_duration_ms": round(db_ms, 2),
    })
    return results


@router.get("/conversations/{conversation_id}")
async def get_conversation(conversation_id: str):
    cached = await cache_get(f"conv:{conversation_id}")
    if cached:
        await record_cache_event(hit=True)
        logger.info("Conversation cache hit", extra={
            "conversation_id": conversation_id, "cache_hit": True,
        })
        return cached

    await record_cache_event(hit=False)

    db = get_db()
    t0 = time.perf_counter()
    conv = await db.conversations.find_one({"_id": ObjectId(conversation_id)})
    db_ms = (time.perf_counter() - t0) * 1000
    await record_db_latency("get_conversation", db_ms)

    if not conv:
        logger.warning("Conversation not found", extra={"conversation_id": conversation_id})
        raise HTTPException(status_code=404, detail="Conversation not found")

    result = _serialize_conversation(conv)
    await cache_set(f"conv:{conversation_id}", result)
    logger.info("Conversation loaded from DB", extra={
        "conversation_id": conversation_id,
        "cache_hit": False,
        "db_operation": "get_conversation",
        "db_duration_ms": round(db_ms, 2),
    })
    return result


@router.delete("/conversations/{conversation_id}")
async def delete_conversation(conversation_id: str):
    db = get_db()
    t0 = time.perf_counter()
    result = await db.conversations.delete_one({"_id": ObjectId(conversation_id)})
    db_ms = (time.perf_counter() - t0) * 1000
    await record_db_latency("delete_conversation", db_ms)

    if result.deleted_count == 0:
        logger.warning("Delete failed - conversation not found", extra={
            "conversation_id": conversation_id,
        })
        raise HTTPException(status_code=404, detail="Conversation not found")

    await cache_delete(f"conv:{conversation_id}")
    await record_conversation_event("deleted")
    logger.info("Conversation deleted", extra={
        "conversation_id": conversation_id,
        "db_operation": "delete_conversation",
        "db_duration_ms": round(db_ms, 2),
    })
    return {"status": "deleted"}


@router.post("/send")
async def send_message(
    message: str = Form(...),
    conversation_id: str = Form(None),
    files: list[UploadFile] = File(default=[]),
):
    db = get_db()

    file_attachments = []
    file_data_for_ai = []
    file_names = []
    total_file_size = 0

    for f in files:
        file_bytes = await f.read()
        ext = os.path.splitext(f.filename or "file")[1]
        stored_name = f"{uuid.uuid4().hex}{ext}"
        file_path = os.path.join(UPLOAD_DIR, stored_name)

        with open(file_path, "wb") as out:
            out.write(file_bytes)

        file_size = len(file_bytes)
        total_file_size += file_size
        file_names.append(f.filename or "file")

        attachment = {
            "filename": stored_name,
            "original_name": f.filename or "file",
            "content_type": f.content_type or "application/octet-stream",
            "size": file_size,
            "url": f"/api/files/{stored_name}",
        }
        file_attachments.append(attachment)
        file_data_for_ai.append({
            "_bytes": file_bytes,
            "content_type": f.content_type or "application/octet-stream",
            "original_name": f.filename or "file",
        })

    if file_attachments:
        content_types = [a["content_type"] for a in file_attachments]
        await record_file_upload(len(file_attachments), total_file_size, content_types)
        logger.info("Files uploaded", extra={
            "file_count": len(file_attachments),
            "file_names": file_names,
            "total_file_size": total_file_size,
        })

    user_message = {
        "role": "user",
        "content": message,
        "files": file_attachments,
        "timestamp": datetime.utcnow(),
    }

    if conversation_id:
        t0 = time.perf_counter()
        conv = await db.conversations.find_one({"_id": ObjectId(conversation_id)})
        db_ms = (time.perf_counter() - t0) * 1000
        await record_db_latency("find_conversation", db_ms)
        if not conv:
            raise HTTPException(status_code=404, detail="Conversation not found")
        history = conv.get("messages", [])
    else:
        history = []

    history.append(user_message)

    logger.info("Sending message to OpenAI", extra={
        "conversation_id": conversation_id or "new",
        "file_count": len(file_attachments),
        "message_length": len(message),
    })

    ai_reply = await get_chat_response(
        [{"role": m["role"], "content": m["content"], "files": m.get("files", [])} for m in history],
        file_data=file_data_for_ai if file_data_for_ai else None,
    )

    assistant_message = {
        "role": "assistant",
        "content": ai_reply,
        "files": [],
        "timestamp": datetime.utcnow(),
    }
    history.append(assistant_message)

    title_text = message[:60] + ("..." if len(message) > 60 else "")
    now = datetime.utcnow()

    t0 = time.perf_counter()
    if conversation_id:
        await db.conversations.update_one(
            {"_id": ObjectId(conversation_id)},
            {"$set": {"messages": history, "updated_at": now}},
        )
        await record_conversation_event("message_added")
    else:
        result = await db.conversations.insert_one({
            "title": title_text,
            "messages": history,
            "created_at": now,
            "updated_at": now,
        })
        conversation_id = str(result.inserted_id)
        await record_conversation_event("created")

    db_ms = (time.perf_counter() - t0) * 1000
    await record_db_latency("save_conversation", db_ms)

    await cache_delete(f"conv:{conversation_id}")

    logger.info("Message exchange complete", extra={
        "conversation_id": conversation_id,
        "db_operation": "save_conversation",
        "db_duration_ms": round(db_ms, 2),
    })

    return {
        "conversation_id": conversation_id,
        "message": assistant_message,
    }

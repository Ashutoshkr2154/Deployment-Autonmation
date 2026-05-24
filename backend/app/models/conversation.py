from pydantic import BaseModel, Field
from datetime import datetime


class FileAttachment(BaseModel):
    filename: str
    original_name: str
    content_type: str
    size: int
    url: str


class Message(BaseModel):
    role: str  # "user" or "assistant"
    content: str
    files: list[FileAttachment] = []
    timestamp: datetime = Field(default_factory=datetime.utcnow)


class Conversation(BaseModel):
    title: str = "New Chat"
    messages: list[Message] = []
    created_at: datetime = Field(default_factory=datetime.utcnow)
    updated_at: datetime = Field(default_factory=datetime.utcnow)


class ChatRequest(BaseModel):
    message: str
    conversation_id: str | None = None


class ConversationSummary(BaseModel):
    id: str
    title: str
    created_at: datetime
    updated_at: datetime
    message_count: int

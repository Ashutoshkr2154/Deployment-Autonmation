import axios from "axios";
import type { Conversation, ConversationSummary } from "@/types";

const API = axios.create({
  baseURL: process.env.NEXT_PUBLIC_API_URL || "",
});

export async function getConversations(): Promise<ConversationSummary[]> {
  const { data } = await API.get("/api/chat/conversations");
  return data;
}

export async function getConversation(id: string): Promise<Conversation> {
  const { data } = await API.get(`/api/chat/conversations/${id}`);
  return data;
}

export async function deleteConversation(id: string): Promise<void> {
  await API.delete(`/api/chat/conversations/${id}`);
}

export async function sendMessage(
  message: string,
  conversationId: string | null,
  files: File[]
): Promise<{ conversation_id: string; message: { role: string; content: string; files: never[]; timestamp: string } }> {
  const form = new FormData();
  form.append("message", message);
  if (conversationId) form.append("conversation_id", conversationId);
  files.forEach((f) => form.append("files", f));

  const { data } = await API.post("/api/chat/send", form, {
    headers: { "Content-Type": "multipart/form-data" },
  });
  return data;
}

export function getFileUrl(filename: string): string {
  const base = process.env.NEXT_PUBLIC_API_URL || "";
  return `${base}/api/files/${filename}`;
}

export function getDownloadUrl(filename: string): string {
  const base = process.env.NEXT_PUBLIC_API_URL || "";
  return `${base}/api/files/${filename}/download`;
}

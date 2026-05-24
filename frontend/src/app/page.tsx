"use client";

import { useState, useEffect, useCallback } from "react";
import Sidebar from "@/components/Sidebar";
import ChatArea from "@/components/ChatArea";
import type { Conversation, ConversationSummary, Message } from "@/types";
import { getConversations, getConversation, deleteConversation, sendMessage } from "@/lib/api";

export default function Home() {
  const [conversations, setConversations] = useState<ConversationSummary[]>([]);
  const [activeConversation, setActiveConversation] = useState<Conversation | null>(null);
  const [activeId, setActiveId] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const [sidebarOpen, setSidebarOpen] = useState(true);

  const loadConversations = useCallback(async () => {
    try {
      const data = await getConversations();
      setConversations(data);
    } catch {
      /* empty */
    }
  }, []);

  useEffect(() => {
    loadConversations();
  }, [loadConversations]);

  const handleSelectConversation = async (id: string) => {
    setActiveId(id);
    setLoading(true);
    try {
      const conv = await getConversation(id);
      setActiveConversation(conv);
    } catch {
      /* empty */
    } finally {
      setLoading(false);
    }
  };

  const handleNewChat = () => {
    setActiveId(null);
    setActiveConversation(null);
  };

  const handleDeleteConversation = async (id: string) => {
    try {
      await deleteConversation(id);
      if (activeId === id) {
        setActiveId(null);
        setActiveConversation(null);
      }
      await loadConversations();
    } catch {
      /* empty */
    }
  };

  const handleSendMessage = async (message: string, files: File[]) => {
    const userMessage: Message = {
      role: "user",
      content: message,
      files: files.map((f) => ({
        filename: f.name,
        original_name: f.name,
        content_type: f.type,
        size: f.size,
        url: URL.createObjectURL(f),
      })),
      timestamp: new Date().toISOString(),
    };

    setActiveConversation((prev) => {
      if (prev) {
        return { ...prev, messages: [...prev.messages, userMessage] };
      }
      return {
        id: "temp",
        title: message.slice(0, 60),
        messages: [userMessage],
        created_at: new Date().toISOString(),
        updated_at: new Date().toISOString(),
      };
    });

    setLoading(true);
    try {
      const response = await sendMessage(message, activeId, files);

      if (!activeId) {
        setActiveId(response.conversation_id);
      }

      const assistantMsg: Message = {
        role: "assistant",
        content: response.message.content,
        files: [],
        timestamp: response.message.timestamp,
      };

      setActiveConversation((prev) => {
        if (!prev) return prev;
        const msgs = prev.messages.filter((m) => m.role !== "assistant" || m.content !== "");
        return {
          ...prev,
          id: response.conversation_id,
          messages: [...msgs, assistantMsg],
        };
      });

      await loadConversations();
    } catch {
      setActiveConversation((prev) => {
        if (!prev) return prev;
        return {
          ...prev,
          messages: [
            ...prev.messages,
            {
              role: "assistant",
              content: "Sorry, something went wrong. Please try again.",
              files: [],
              timestamp: new Date().toISOString(),
            },
          ],
        };
      });
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="flex h-screen">
      <Sidebar
        conversations={conversations}
        activeId={activeId}
        isOpen={sidebarOpen}
        onToggle={() => setSidebarOpen(!sidebarOpen)}
        onSelect={handleSelectConversation}
        onNewChat={handleNewChat}
        onDelete={handleDeleteConversation}
      />
      <ChatArea
        conversation={activeConversation}
        loading={loading}
        sidebarOpen={sidebarOpen}
        onToggleSidebar={() => setSidebarOpen(!sidebarOpen)}
        onSendMessage={handleSendMessage}
      />
    </div>
  );
}

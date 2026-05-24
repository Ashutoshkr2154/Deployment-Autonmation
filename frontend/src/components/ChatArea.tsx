"use client";

import { useRef, useEffect } from "react";
import { PanelLeftOpen } from "lucide-react";
import MessageBubble from "./MessageBubble";
import ChatInput from "./ChatInput";
import type { Conversation } from "@/types";

interface Props {
  conversation: Conversation | null;
  loading: boolean;
  sidebarOpen: boolean;
  onToggleSidebar: () => void;
  onSendMessage: (message: string, files: File[]) => void;
}

export default function ChatArea({ conversation, loading, sidebarOpen, onToggleSidebar, onSendMessage }: Props) {
  const messagesEndRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [conversation?.messages]);

  const messages = conversation?.messages ?? [];

  return (
    <main className="flex-1 flex flex-col min-w-0">
      {/* Header */}
      <header className="flex items-center gap-3 px-4 py-3 border-b border-gray-800">
        {!sidebarOpen && (
          <button onClick={onToggleSidebar} className="p-1.5 rounded-lg hover:bg-chat-hover transition-colors">
            <PanelLeftOpen size={20} />
          </button>
        )}
        <h1 className="text-sm font-medium truncate">
          {conversation?.title || "AI Chat Assistant"}
        </h1>
      </header>

      {/* Messages */}
      <div className="flex-1 overflow-y-auto scrollbar-thin">
        {messages.length === 0 ? (
          <div className="flex flex-col items-center justify-center h-full text-gray-500 px-4">
            <div className="w-16 h-16 rounded-full bg-accent/20 flex items-center justify-center mb-4">
              <svg className="w-8 h-8 text-accent" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={1.5} d="M8 10h.01M12 10h.01M16 10h.01M9 16H5a2 2 0 01-2-2V6a2 2 0 012-2h14a2 2 0 012 2v8a2 2 0 01-2 2h-5l-5 5v-5z" />
              </svg>
            </div>
            <p className="text-lg font-medium text-gray-300 mb-2">How can I help you today?</p>
            <p className="text-sm text-center max-w-md">
              Ask me anything or attach files (PDF, Word, Excel, images) for analysis.
            </p>
          </div>
        ) : (
          <div className="max-w-3xl mx-auto px-4 py-6 space-y-6">
            {messages.map((msg, i) => (
              <MessageBubble key={i} message={msg} />
            ))}
            {loading && (
              <div className="flex gap-3">
                <div className="w-8 h-8 rounded-full bg-accent flex items-center justify-center shrink-0 text-white text-xs font-bold">
                  AI
                </div>
                <div className="flex items-center gap-1.5 pt-2">
                  <span className="w-2 h-2 bg-gray-400 rounded-full animate-bounce" style={{ animationDelay: "0ms" }} />
                  <span className="w-2 h-2 bg-gray-400 rounded-full animate-bounce" style={{ animationDelay: "150ms" }} />
                  <span className="w-2 h-2 bg-gray-400 rounded-full animate-bounce" style={{ animationDelay: "300ms" }} />
                </div>
              </div>
            )}
            <div ref={messagesEndRef} />
          </div>
        )}
      </div>

      {/* Input */}
      <ChatInput onSend={onSendMessage} disabled={loading} />
    </main>
  );
}

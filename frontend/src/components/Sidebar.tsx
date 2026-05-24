"use client";

import { MessageSquarePlus, Trash2, MessageSquare } from "lucide-react";
import type { ConversationSummary } from "@/types";

interface Props {
  conversations: ConversationSummary[];
  activeId: string | null;
  isOpen: boolean;
  onToggle: () => void;
  onSelect: (id: string) => void;
  onNewChat: () => void;
  onDelete: (id: string) => void;
}

export default function Sidebar({ conversations, activeId, isOpen, onSelect, onNewChat, onDelete }: Props) {
  return (
    <aside
      className={`${
        isOpen ? "w-72" : "w-0"
      } bg-sidebar flex flex-col transition-all duration-300 overflow-hidden border-r border-gray-800`}
    >
      <div className="p-3">
        <button
          onClick={onNewChat}
          className="flex items-center gap-2 w-full rounded-lg border border-gray-700 px-3 py-3 text-sm hover:bg-chat-hover transition-colors"
        >
          <MessageSquarePlus size={18} />
          <span>New Chat</span>
        </button>
      </div>

      <nav className="flex-1 overflow-y-auto scrollbar-thin px-2 pb-4">
        {conversations.length === 0 && (
          <p className="text-gray-500 text-sm text-center mt-8">No conversations yet</p>
        )}
        {conversations.map((c) => (
          <div
            key={c.id}
            className={`group flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm cursor-pointer mb-0.5 transition-colors ${
              activeId === c.id ? "bg-chat-hover text-white" : "text-gray-400 hover:bg-chat-hover hover:text-white"
            }`}
            onClick={() => onSelect(c.id)}
          >
            <MessageSquare size={16} className="shrink-0" />
            <span className="truncate flex-1">{c.title}</span>
            <button
              onClick={(e) => {
                e.stopPropagation();
                onDelete(c.id);
              }}
              className="opacity-0 group-hover:opacity-100 p-1 hover:text-red-400 transition-all"
            >
              <Trash2 size={14} />
            </button>
          </div>
        ))}
      </nav>
    </aside>
  );
}

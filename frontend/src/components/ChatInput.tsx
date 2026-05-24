"use client";

import { useState, useRef, useCallback } from "react";
import { Send, Paperclip, X, FileText, FileImage, FileSpreadsheet, File as FileIcon } from "lucide-react";

interface Props {
  onSend: (message: string, files: File[]) => void;
  disabled: boolean;
}

function getFileIcon(type: string) {
  if (type.startsWith("image/")) return <FileImage size={16} className="text-purple-400" />;
  if (type.includes("pdf")) return <FileText size={16} className="text-red-400" />;
  if (type.includes("word") || type.includes("document")) return <FileText size={16} className="text-blue-400" />;
  if (type.includes("sheet") || type.includes("excel")) return <FileSpreadsheet size={16} className="text-green-400" />;
  return <FileIcon size={16} className="text-gray-400" />;
}

export default function ChatInput({ onSend, disabled }: Props) {
  const [message, setMessage] = useState("");
  const [files, setFiles] = useState<File[]>([]);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const textareaRef = useRef<HTMLTextAreaElement>(null);

  const handleSubmit = useCallback(() => {
    const trimmed = message.trim();
    if (!trimmed && files.length === 0) return;
    onSend(trimmed || "Please analyze the attached file(s).", files);
    setMessage("");
    setFiles([]);
    if (textareaRef.current) {
      textareaRef.current.style.height = "auto";
    }
  }, [message, files, onSend]);

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === "Enter" && !e.shiftKey) {
      e.preventDefault();
      handleSubmit();
    }
  };

  const handleFileChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    if (e.target.files) {
      setFiles((prev) => [...prev, ...Array.from(e.target.files!)]);
    }
    if (fileInputRef.current) fileInputRef.current.value = "";
  };

  const removeFile = (index: number) => {
    setFiles((prev) => prev.filter((_, i) => i !== index));
  };

  const handleTextareaInput = (e: React.ChangeEvent<HTMLTextAreaElement>) => {
    setMessage(e.target.value);
    const ta = e.target;
    ta.style.height = "auto";
    ta.style.height = Math.min(ta.scrollHeight, 200) + "px";
  };

  return (
    <div className="px-4 pb-4 pt-2">
      <div className="max-w-3xl mx-auto">
        {files.length > 0 && (
          <div className="flex flex-wrap gap-2 mb-2">
            {files.map((f, i) => (
              <div
                key={i}
                className="flex items-center gap-2 bg-gray-800 rounded-lg px-3 py-1.5 text-sm border border-gray-700"
              >
                {getFileIcon(f.type)}
                <span className="truncate max-w-[150px] text-gray-300">{f.name}</span>
                <button onClick={() => removeFile(i)} className="hover:text-red-400 transition-colors">
                  <X size={14} />
                </button>
              </div>
            ))}
          </div>
        )}

        <div className="flex items-end gap-2 bg-chat-input rounded-2xl border border-gray-700 focus-within:border-gray-500 transition-colors px-4 py-3">
          <button
            onClick={() => fileInputRef.current?.click()}
            disabled={disabled}
            className="p-1 rounded-lg hover:bg-gray-700 transition-colors text-gray-400 hover:text-white disabled:opacity-50"
          >
            <Paperclip size={20} />
          </button>

          <input
            ref={fileInputRef}
            type="file"
            multiple
            onChange={handleFileChange}
            className="hidden"
            accept=".pdf,.doc,.docx,.xls,.xlsx,.txt,.csv,.json,.md,.png,.jpg,.jpeg,.gif,.webp"
          />

          <textarea
            ref={textareaRef}
            value={message}
            onChange={handleTextareaInput}
            onKeyDown={handleKeyDown}
            placeholder="Message AI Assistant..."
            disabled={disabled}
            rows={1}
            className="flex-1 bg-transparent text-gray-100 placeholder-gray-500 resize-none outline-none text-sm leading-6 max-h-[200px]"
          />

          <button
            onClick={handleSubmit}
            disabled={disabled || (!message.trim() && files.length === 0)}
            className="p-1.5 rounded-lg bg-white text-black hover:bg-gray-200 transition-colors disabled:opacity-30 disabled:cursor-not-allowed"
          >
            <Send size={18} />
          </button>
        </div>

        <p className="text-center text-xs text-gray-600 mt-2">
          AI can make mistakes. Verify important information.
        </p>
      </div>
    </div>
  );
}

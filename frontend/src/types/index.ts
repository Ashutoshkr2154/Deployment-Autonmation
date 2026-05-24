export interface FileAttachment {
  filename: string;
  original_name: string;
  content_type: string;
  size: number;
  url: string;
}

export interface Message {
  role: "user" | "assistant";
  content: string;
  files: FileAttachment[];
  timestamp: string;
}

export interface Conversation {
  id: string;
  title: string;
  messages: Message[];
  created_at: string;
  updated_at: string;
}

export interface ConversationSummary {
  id: string;
  title: string;
  created_at: string;
  updated_at: string;
  message_count: number;
}

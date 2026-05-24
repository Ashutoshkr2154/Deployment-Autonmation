"use client";

import { FileText, FileSpreadsheet, FileImage, File, Download } from "lucide-react";
import type { FileAttachment } from "@/types";
import { getFileUrl, getDownloadUrl } from "@/lib/api";

interface Props {
  file: FileAttachment;
}

function getIcon(contentType: string) {
  if (contentType.startsWith("image/")) return <FileImage size={20} className="text-purple-400" />;
  if (contentType.includes("pdf")) return <FileText size={20} className="text-red-400" />;
  if (contentType.includes("word") || contentType.includes("document"))
    return <FileText size={20} className="text-blue-400" />;
  if (contentType.includes("sheet") || contentType.includes("excel"))
    return <FileSpreadsheet size={20} className="text-green-400" />;
  return <File size={20} className="text-gray-400" />;
}

function formatSize(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export default function FilePreview({ file }: Props) {
  const isImage = file.content_type.startsWith("image/");
  const isLocalBlob = file.url.startsWith("blob:");
  const fileUrl = isLocalBlob ? file.url : getFileUrl(file.filename);
  const downloadUrl = isLocalBlob ? file.url : getDownloadUrl(file.filename);

  if (isImage) {
    return (
      <div className="relative group rounded-lg overflow-hidden border border-gray-700 max-w-xs">
        <img
          src={fileUrl}
          alt={file.original_name}
          className="max-h-64 object-contain rounded-lg"
        />
        <div className="absolute inset-0 bg-black/50 opacity-0 group-hover:opacity-100 transition-opacity flex items-center justify-center">
          <a
            href={downloadUrl}
            download={file.original_name}
            className="p-2 bg-white/20 rounded-full hover:bg-white/30 transition-colors"
            onClick={(e) => e.stopPropagation()}
          >
            <Download size={20} className="text-white" />
          </a>
        </div>
        <p className="absolute bottom-0 left-0 right-0 bg-black/60 text-xs text-gray-300 px-2 py-1 truncate">
          {file.original_name}
        </p>
      </div>
    );
  }

  return (
    <div className="flex items-center gap-3 rounded-lg border border-gray-700 bg-gray-800/50 px-3 py-2.5 max-w-xs">
      {getIcon(file.content_type)}
      <div className="flex-1 min-w-0">
        <p className="text-sm truncate text-gray-200">{file.original_name}</p>
        <p className="text-xs text-gray-500">{formatSize(file.size)}</p>
      </div>
      <a
        href={downloadUrl}
        download={file.original_name}
        className="p-1.5 rounded-lg hover:bg-gray-700 transition-colors"
        onClick={(e) => e.stopPropagation()}
      >
        <Download size={16} className="text-gray-400" />
      </a>
    </div>
  );
}

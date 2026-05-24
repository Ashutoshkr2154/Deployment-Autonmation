import base64
import io
from pathlib import Path

from PyPDF2 import PdfReader
from docx import Document
from openpyxl import load_workbook
from PIL import Image


def extract_text_from_pdf(file_bytes: bytes) -> str:
    reader = PdfReader(io.BytesIO(file_bytes))
    text_parts = []
    for page in reader.pages:
        text = page.extract_text()
        if text:
            text_parts.append(text)
    return "\n".join(text_parts)


def extract_text_from_docx(file_bytes: bytes) -> str:
    doc = Document(io.BytesIO(file_bytes))
    return "\n".join(p.text for p in doc.paragraphs if p.text.strip())


def extract_text_from_excel(file_bytes: bytes) -> str:
    wb = load_workbook(io.BytesIO(file_bytes), read_only=True)
    text_parts = []
    for sheet_name in wb.sheetnames:
        ws = wb[sheet_name]
        text_parts.append(f"--- Sheet: {sheet_name} ---")
        for row in ws.iter_rows(values_only=True):
            cells = [str(c) if c is not None else "" for c in row]
            text_parts.append(" | ".join(cells))
    wb.close()
    return "\n".join(text_parts)


def encode_image_to_base64(file_bytes: bytes) -> str:
    return base64.b64encode(file_bytes).decode("utf-8")


def is_image(content_type: str) -> bool:
    return content_type.startswith("image/")


def get_file_text(file_bytes: bytes, content_type: str, filename: str) -> str | None:
    """Extract text content from supported file types."""
    ext = Path(filename).suffix.lower()

    if content_type == "application/pdf" or ext == ".pdf":
        return extract_text_from_pdf(file_bytes)

    if content_type in (
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "application/msword",
    ) or ext in (".docx", ".doc"):
        return extract_text_from_docx(file_bytes)

    if content_type in (
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "application/vnd.ms-excel",
    ) or ext in (".xlsx", ".xls"):
        return extract_text_from_excel(file_bytes)

    if content_type.startswith("text/") or ext in (".txt", ".csv", ".json", ".md", ".log"):
        return file_bytes.decode("utf-8", errors="replace")

    return None

import os
from fastapi import APIRouter, HTTPException
from fastapi.responses import FileResponse
from ..config import settings
from ..logging_config import get_logger

logger = get_logger("files")
router = APIRouter(prefix="/api/files", tags=["files"])


@router.get("/{filename}")
async def get_file(filename: str):
    file_path = os.path.join(settings.UPLOAD_DIR, filename)
    if not os.path.isfile(file_path):
        logger.warning("File not found for preview", extra={"file_names": [filename]})
        raise HTTPException(status_code=404, detail="File not found")
    logger.info("File served for preview", extra={"file_names": [filename]})
    return FileResponse(file_path, filename=filename)


@router.get("/{filename}/download")
async def download_file(filename: str):
    file_path = os.path.join(settings.UPLOAD_DIR, filename)
    if not os.path.isfile(file_path):
        logger.warning("File not found for download", extra={"file_names": [filename]})
        raise HTTPException(status_code=404, detail="File not found")
    logger.info("File downloaded", extra={"file_names": [filename]})
    return FileResponse(
        file_path,
        filename=filename,
        media_type="application/octet-stream",
    )

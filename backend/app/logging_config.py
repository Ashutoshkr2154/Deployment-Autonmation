import logging
import json
import sys
import time
import uuid
from contextvars import ContextVar

request_id_var: ContextVar[str] = ContextVar("request_id", default="-")

class JSONFormatter(logging.Formatter):
    """Structured JSON formatter that CloudWatch Logs Insights can query."""

    def format(self, record: logging.LogRecord) -> str:
        log_data = {
            "timestamp": self.formatTime(record, self.datefmt),
            "level": record.levelname,
            "logger": record.name,
            "message": record.getMessage(),
            "request_id": request_id_var.get("-"),
        }

        if record.exc_info and record.exc_info[0] is not None:
            log_data["exception"] = self.formatException(record.exc_info)

        for attr in ("method", "path", "status_code", "duration_ms", "client_ip",
                      "user_agent", "conversation_id", "file_count", "file_names",
                      "total_file_size", "openai_model", "openai_tokens",
                      "openai_duration_ms", "cache_hit", "db_operation",
                      "db_duration_ms", "error_detail"):
            val = getattr(record, attr, None)
            if val is not None:
                log_data[attr] = val

        return json.dumps(log_data, default=str)


def setup_logging(log_level: str = "INFO"):
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(JSONFormatter())

    root = logging.getLogger()
    root.handlers.clear()
    root.addHandler(handler)
    root.setLevel(getattr(logging, log_level.upper(), logging.INFO))

    # Quiet noisy libraries
    for name in ("uvicorn.access", "httpcore", "httpx", "botocore", "urllib3"):
        logging.getLogger(name).setLevel(logging.WARNING)

    logging.getLogger("uvicorn.error").setLevel(logging.INFO)


def get_logger(name: str) -> logging.Logger:
    return logging.getLogger(name)

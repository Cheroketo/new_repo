"""HTTP-клиент отдельного сервиса уведомлений."""

import os
from uuid import UUID

import httpx

from app.monitor import request_id


class NotificationIntegrationError(Exception):
    """Сервис уведомлений не подтвердил запрос."""


def _notification_url(path: str) -> str:
    base_url = os.getenv("NOTIFICATIONS_URL", "http://127.0.0.1:8001")
    return f"{base_url.rstrip('/')}/{path}"


def notification_ready() -> bool:
    try:
        response = httpx.get(
            _notification_url("ready"),
            timeout=0.5,
            headers={"X-Request-ID": request_id.get()},
        )
    except httpx.HTTPError:
        return False
    return response.status_code == 200


def send_notification(message_id: UUID, text: str, recipient: str | None = None) -> None:
    payload = {"message_id": str(message_id), "text": text, "recipient": recipient}
    try:
        response = httpx.post(
            _notification_url("notifications"),
            headers={"X-Request-ID": request_id.get()},
            json=payload,
            timeout=3.0,
        )
    except httpx.RequestError as exc:
        raise NotificationIntegrationError("Сервис уведомлений недоступен.") from exc

    if response.status_code not in (200, 201):
        raise NotificationIntegrationError(
            f"Сервис уведомлений не принял запрос (HTTP {response.status_code})."
        )

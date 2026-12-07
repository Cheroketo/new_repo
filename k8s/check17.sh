#!/usr/bin/env bash
set -euo pipefail

phase=${1:-}
message_id=${2:-}
context=${3:-kind-ri-lab}
case "$phase" in
  before|after) ;;
  *) printf 'Использование: bash k8s/check17.sh before|after MESSAGE_ID [CONTEXT]\n' >&2; exit 2 ;;
esac
[[ -n "$message_id" ]] || { printf 'Нужен MESSAGE_ID.\n' >&2; exit 2; }

kube=(kubectl --context "$context" -n ri-p16)
"${kube[@]}" get pods -l app=ri-notify
"${kube[@]}" exec -i deployment/ri-notify -- python - "$phase" "$message_id" <<'PY'
import json
import sqlite3
import sys
from contextlib import closing
from hashlib import sha256
from pathlib import Path
from urllib.request import Request, urlopen
from uuid import UUID

phase, supplied_id = sys.argv[1:]
message_id = str(UUID(supplied_id))
root = Path("/app/var")
messages = root / "messages"
target = messages / f"{message_id}.txt"
url = "http://127.0.0.1:8001"


def inspect_storage():
    files = sorted(path.name for path in messages.glob("*.txt"))
    count = files.count(target.name)
    print(f"Всего файлов: {len(files)} | файлов для этого ID: {count}")
    assert count == 1
    print(f"Файл: {target}")
    fingerprint = sha256(target.read_bytes()).hexdigest()
    print(f"SHA256: {fingerprint}")
    with closing(sqlite3.connect("file:/app/var/processed_ids.sqlite3?mode=ro", uri=True)) as db:
        rows, = db.execute(
            "SELECT COUNT(*) FROM messages WHERE message_id = ?", (message_id,)
        ).fetchone()
    print(f"Записей SQLite для этого ID: {rows}")
    assert rows == 1
    return files, fingerprint


for path in ("/health", "/ready"):
    with urlopen(url + path, timeout=5) as response:
        print(f"GET {path} → HTTP {response.status}")

if phase == "after":
    print("После замены Pod, до повторного запроса")
    original = inspect_storage()

payload = json.dumps({"message_id": message_id, "text": "Учебное уведомление p17"}).encode()
request = Request(url + "/notifications", data=payload, headers={"Content-Type": "application/json"})
print(f"POST /notifications, message_id={message_id}")
expected = (201, "created") if phase == "before" else (200, "duplicate")
with urlopen(request, timeout=5) as response:
    raw = response.read().decode()
    print(f"HTTP {response.status} {raw}")
    assert (response.status, json.loads(raw)["status"]) == expected

current = inspect_storage()
if phase == "after":
    assert original == current
    print("После повтора список файлов и SHA256 совпадают.")
PY

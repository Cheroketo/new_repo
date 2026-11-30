#!/usr/bin/env bash
set -euo pipefail

result=$(mktemp)
trap 'rm -f "$result"' EXIT
request() {
  local expected=$1 code
  shift
  code=$(curl -sS --max-time 15 -o "$result" -w '%{http_code}' "$@")
  printf 'HTTP %s ' "$code"
  cat "$result"
  printf '\n'
  [[ "$code" == "$expected" ]]
}

printf '\nКонтейнеры в сети ri-p14\n'
docker ps --filter network=ri-p14 --format 'table {{.Names}}\t{{.Image}}\t{{.Ports}}'
printf '\nАдрес уведомлений внутри Docker: '
docker exec ri-predict-p14 printenv NOTIFICATIONS_URL
printf '\nГотовность предсказаний (18080)\n'
request 200 http://127.0.0.1:18080/ready
printf '\nГотовность уведомлений (18081)\n'
request 200 http://127.0.0.1:18081/ready
printf '\nPOST /predict\n'
request 200 http://127.0.0.1:18080/predict -H 'Content-Type: application/json' \
  -d '{"sepal_length":5.1,"sepal_width":3.5,"petal_length":1.4,"petal_width":0.2}'

message_id=$(uuidgen | tr '[:upper:]' '[:lower:]')
body=$(printf '{"message_id":"%s","text":"Учебное уведомление"}' "$message_id")
printf '\nДва POST /notifications, message_id=%s\n' "$message_id"
request 201 http://127.0.0.1:18081/notifications -H 'Content-Type: application/json' -d "$body"
request 200 http://127.0.0.1:18081/notifications -H 'Content-Type: application/json' -d "$body"

printf '\nПодключённый том\n'
mount_source=$(docker inspect ri-notify-p14 --format '{{range .Mounts}}{{if eq .Destination "/app/var"}}{{.Name}}{{end}}{{end}}')
printf '%s -> /app/var\n' "$mount_source"
[[ "$mount_source" == ri-notify-data-p14 ]]
docker exec -i ri-notify-p14 python - "$message_id" <<'PY'
import sqlite3
import sys
from contextlib import closing
from pathlib import Path

message_id = sys.argv[1]
root = Path("/app/var")
files = list((root / "messages").glob(f"*{message_id}*.txt"))
with closing(sqlite3.connect("file:/app/var/processed_ids.sqlite3?mode=ro", uri=True)) as db:
    rows, = db.execute(
        "SELECT COUNT(*) FROM messages WHERE message_id = ?", (message_id,)
    ).fetchone()
print(f"Файлы для этого ID: {len(files)}")
assert files == [root / "messages" / f"{message_id}.txt"]
print(files[0])
print(f"Записи для этого ID в processed_ids.sqlite3: {rows}")
assert rows == 1
PY

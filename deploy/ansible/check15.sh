#!/usr/bin/env bash
set -euo pipefail

phase=${1:-}
case "$phase" in
  before) level=INFO; expected=201 ;;
  after) level=DEBUG; expected=200 ;;
  *) printf 'Использование: bash deploy/ansible/check15.sh before|after\n' >&2; exit 2 ;;
esac

dir=$(cd "$(dirname "$0")" && pwd)
notify_url=http://127.0.0.1:28081
predict_url=http://127.0.0.1:28080
checkpoint="$dir/generated/check15.state"
result=$(mktemp)
trap 'rm -f "$result"' EXIT

request() {
  local expected_code=$1 code
  shift
  code=$(curl -sS --max-time 10 -o "$result" -w '%{http_code}' "$@")
  printf 'HTTP %s ' "$code"
  cat "$result"
  printf '\n'
  [[ "$code" == "$expected_code" ]]
}

docker ps -a --filter name=ri-notify --filter name=ri-predict \
  --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
printf '\nСгенерированный notify.env\n'
cat "$dir/generated/notify.env"
printf '\nПеременные в ri-notify-p15\n'
docker exec ri-notify-p15 printenv NOTIFICATIONS_DATA_DIR LOG_LEVEL
[[ "$(docker exec ri-notify-p15 printenv LOG_LEVEL)" == "$level" ]]
container_id=$(docker inspect ri-notify-p15 --format '{{.Id}}')
volume=$(docker inspect ri-notify-p15 --format '{{range .Mounts}}{{if eq .Destination "/app/var"}}{{.Name}}{{end}}{{end}}')
printf 'Контейнер: %.12s | том: %s\n' "$container_id" "$volume"
[[ "$volume" == ri-notify-data-p15 ]]

printf '\nGET /ready — предсказания\n'
request 200 "$predict_url/ready"
printf '\nGET /ready — уведомления\n'
request 200 "$notify_url/ready"

fingerprint() {
  docker exec -i ri-notify-p15 python - "$message_id" <<'PY'
from contextlib import closing
from hashlib import sha256
from pathlib import Path
import sqlite3
import sys

message_id = sys.argv[1]
root = Path("/app/var")
files = sorted((root / "messages").glob("*.txt"))
file = root / "messages" / f"{message_id}.txt"
assert files.count(file) == 1
with closing(sqlite3.connect("file:/app/var/processed_ids.sqlite3?mode=ro", uri=True)) as db:
    count, = db.execute("SELECT COUNT(*) FROM messages WHERE message_id = ?", (message_id,)).fetchone()
assert count == 1
print(f"Всего файлов: {len(files)}")
print(f"Файлов для этого ID: {files.count(file)} | записей SQLite: {count}")
print(f"SHA256 файла: {sha256(file.read_bytes()).hexdigest()}")
PY
}

if [[ "$phase" == before ]]; then
  message_id=$(uuidgen | tr '[:upper:]' '[:lower:]')
else
  [[ -s "$checkpoint" ]] || { printf 'Сначала выполните before.\n' >&2; exit 1; }
  IFS= read -r message_id < "$checkpoint"
  old_container=$(sed -n '2p' "$checkpoint")
  baseline=$(tail -n +3 "$checkpoint")
  printf '\nДо повтора: проверка файла и SQLite после обновления\n'
  current=$(fingerprint)
  printf '%s\n' "$current"
  [[ "$current" == "$baseline" ]]
  printf 'ID контейнера до/после: %.12s → %.12s\n' "$old_container" "$container_id"
fi

body=$(printf '{"message_id":"%s","text":"Учебное уведомление p15"}' "$message_id")
printf '\nPOST /notifications, message_id=%s\n' "$message_id"
request "$expected" "$notify_url/notifications" -H 'Content-Type: application/json' -d "$body"
current=$(fingerprint)
printf '%s\n' "$current"
if [[ "$phase" == before ]]; then
  printf '%s\n' "$message_id" "$container_id" "$current" > "$checkpoint"
else
  [[ "$current" == "$baseline" && "$(cat "$result")" == *'"status":"duplicate"'* ]]
fi

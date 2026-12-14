#!/usr/bin/env bash
set -euo pipefail

container=ri-tf-notify
url="http://127.0.0.1:${1:-18091}"
result=$(mktemp)
trap 'rm -f "$result"' EXIT

request() {
  local expected=$1 status
  shift
  status=$(curl -sS --max-time 10 -o "$result" -w '%{http_code}' "$@")
  printf 'HTTP %s ' "$status"
  cat "$result"
  printf '\n'
  [[ "$status" == "$expected" ]]
}

files() {
  docker exec "$container" sh -c 'if [ -d /app/var/messages ]; then ls -1 /app/var/messages; fi'
}

print_files() {
  printf '%s\n' "${1:-(пусто)}"
}

printf 'GET %s/ready\n' "$url"
request 200 "$url/ready"
printf '\nСеть и том\n'
docker inspect --format 'Сети: {{range $name, $network := .NetworkSettings.Networks}}{{println $name}}{{end}}Том: {{range .Mounts}}{{println .Name "->" .Destination}}{{end}}' "$container"

id=$(uuidgen | tr '[:upper:]' '[:lower:]')
body=$(printf '{"message_id":"%s","text":"Учебное уведомление tf19"}' "$id")
before=$(files)
printf '\nФайлы до запроса\n'
print_files "$before"
printf '\nPOST %s/notifications\nТело: %s\n' "$url" "$body"
request 201 "$url/notifications" -H 'Content-Type: application/json' --data "$body"
[[ "$(cat "$result")" == *'"status":"created"'* ]]
first=$(files)
printf 'Файлы после первого запроса\n'
print_files "$first"
expected=$(printf '%s\n%s\n' "$before" "$id.txt" | sed '/^$/d' | LC_ALL=C sort)
[[ "$(printf '%s\n' "$first" | LC_ALL=C sort)" == "$expected" ]]

printf '\nПовтор POST с тем же message_id и текстом\n'
request 200 "$url/notifications" -H 'Content-Type: application/json' --data "$body"
[[ "$(cat "$result")" == *'"status":"duplicate"'* ]]
second=$(files)
printf 'Файлы после второго запроса\n'
print_files "$second"
[[ "$first" == "$second" ]]
printf 'Итог: добавился ровно один файл. Повторный запрос список не изменил.\n'

#!/usr/bin/env bash
set -euo pipefail

context=${1:-kind-ri-lab}
kube=(kubectl --context "$context" -n ri-p16)
predict=http://127.0.0.1:38080
notify=http://127.0.0.1:38081
result=$(mktemp)
trap 'rm -f "$result"' EXIT

request() {
  local expected=$1 code
  shift
  code=$(curl -sS --max-time 10 -o "$result" -w '%{http_code}' "$@")
  printf 'HTTP %s ' "$code"
  cat "$result"
  printf '\n'
  [[ "$code" == "$expected" ]]
}

files() {
  "${kube[@]}" exec deployment/ri-notify --     sh -c 'if [ -d /app/var/messages ]; then ls -1 /app/var/messages; fi'
}

printf 'Адрес уведомлений внутри Pod предсказаний\n'
"${kube[@]}" exec deployment/ri-predict -- printenv NOTIFICATIONS_URL
printf '\nGET /ready — предсказания\n'
request 200 "$predict/ready"
printf '\nGET /ready — уведомления\n'
request 200 "$notify/ready"

baseline=$(files)
printf '\nPOST /predict\n'
request 200 "$predict/predict" -H 'Content-Type: application/json'   -d '{"sepal_length":5.1,"sepal_width":3.5,"petal_length":1.4,"petal_width":0.2}'
after_predict=$(files)
printf 'Файлы в Pod уведомлений после /predict\n%s\n' "$after_predict"
[[ "$baseline" != "$after_predict" ]]

message_id=$(uuidgen | tr '[:upper:]' '[:lower:]')
body=$(printf '{"message_id":"%s","text":"Учебное уведомление p16"}' "$message_id")
printf '\nPOST /notifications, message_id=%s\n' "$message_id"
request 201 "$notify/notifications" -H 'Content-Type: application/json' -d "$body"
[[ "$(cat "$result")" == *'"status":"created"'* ]]
first=$(files)
printf 'Файлы после первого запроса\n%s\n' "$first"
printf '%s\n' "$first" | grep -Fxq "$message_id.txt"

printf '\nПовтор POST /notifications, message_id=%s\n' "$message_id"
request 200 "$notify/notifications" -H 'Content-Type: application/json' -d "$body"
[[ "$(cat "$result")" == *'"status":"duplicate"'* ]]
second=$(files)
printf 'Файлы после повтора\n%s\n' "$second"
[[ "$first" == "$second" ]]
printf 'Списки совпадают: для указанного ID остался один файл.\n'

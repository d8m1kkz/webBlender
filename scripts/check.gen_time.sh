#!/usr/bin/env bash
# Прогоняет gen на разных параметрах корзины и печатает время генерации каждой модели.
# Время — от отправки POST /params до ответа «модель готова» (расчёт в Blender и экспорт GLB, без передачи модели клиенту)
# минус время пустого запроса (GET /params, среднее из трёх): остаётся сама генерация, без сети.
# Корзина общая: во время прогона её изменения видят все открытые страницы. В конце возвращаются исходные параметры.
# Использование: scripts/check.gen_time.sh [адрес gen] [повторов]
# Пример:        scripts/check.gen_time.sh http://127.0.0.1:8081 3
set -euo pipefail
export LC_ALL=C  # десятичная точка в числах

URL="${1:-http://127.0.0.1:8081}"
REPEATS="${2:-3}"

# x y z толщина высота_выемки шаг_перфорации
CASES=(
	"20 20 20 0.8 10 10"
	"100 100 50 0.8 10 10"
	"256 256 150 0.8 10 10"  # 150 — наибольшая высота, которую принимает gen
)

post() {  # печатает код ответа и время в секундах
	curl -s -o /dev/null -w '%{http_code} %{time_total}' -H 'Content-Type: application/json' -d "$1" "$URL/params"
}

# Ответ GET /params годится как тело POST: лишнее поле version сервер пропускает
initial=$(curl -sS --fail "$URL/params")
trap 'echo "Возвращаю исходные параметры: $(post "$initial")"' EXIT

# Пустой прогон: время ответа без расчёта модели
empty=$(for i in 1 2 3; do
	curl -sS --fail -o /dev/null -w '%{time_total}\n' "$URL/params"
done | awk '{ sum += $1 } END { printf "%.3f", sum / NR }')

echo "$URL, повторов: $REPEATS, время в секундах"
echo "Пустой запрос: $empty (уже вычтен из результатов)"
printf '%5s %5s %5s %9s %9s %11s | %6s %6s %6s\n' x y z thickness excav_h perforation min avg max
for case in "${CASES[@]}"; do
	read -r x y z t e p <<< "$case"
	body="{\"x\":$x,\"y\":$y,\"z\":$z,\"thickness\":$t,\"excavation_height\":$e,\"perforation\":$p}"
	for ((i = 0; i < REPEATS; i++)); do
		post "$body"
		echo
		sleep 1  # воркер чистит память после ответа — чтобы это не попало в следующий замер
	done | awk -v empty="$empty" -v row="$(printf '%5s %5s %5s %9s %9s %11s' "$x" "$y" "$z" "$t" "$e" "$p")" '
		$1 != 200 { errors = errors " " $1; next }
		{ t = $2 - empty; n++; sum += t; if (n == 1 || t < min) min = t; if (n == 1 || t > max) max = t }
		END {
			if (n) printf "%s | %6.2f %6.2f %6.2f", row, min, sum / n, max
			else printf "%s | нет замеров", row
			print (errors ? "  ошибки HTTP:" errors : "")
		}'
done

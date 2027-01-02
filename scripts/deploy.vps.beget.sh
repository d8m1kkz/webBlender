#!/usr/bin/env bash
# Деплой gen и caddy (compose.vps.yml) на VPS Beget: первый и повторный (обновление).
# Запускается вручную на рабочем компьютере.
# Рассчитан на готовый сервер: Docker и docker compose уже установлены и запущены, вход по SSH под root.
# Образ gen берётся с Docker Hub: его собирает и отправляет туда GitHub Actions (.github/workflows/build-gen.yml).
# Использование: scripts/deploy.vps.beget.sh <IP> [домен]   — без домена: <IP через дефисы>.sslip.io
# Вход по SSH: ключ ~/.ssh/beget_root.
# Ключ самого VPS принимается по accept-new (см. .claude/CLAUDE.md). Если после переустановки
# VPS ssh отказывается подключаться: ssh-keygen -R <IP>
set -euo pipefail
cd "$(dirname "$0")/.." # корень проекта: там compose-файлы

IP=${1:?укажите IP-адрес VPS}
SITE_HOST=${2:-${IP//./-}.sslip.io}
URL="https://$SITE_HOST"

# Сообщить об ошибке и выйти
fail() {
	echo "$*" >&2
	exit 1
}

SSH=(ssh -i ~/.ssh/beget_root -o StrictHostKeyChecking=accept-new "root@$IP")

echo "== Деплой на $IP"
# Одним подключением: передать compose-файлы, записать SITE_HOST, скачать образы и запустить.
# .env нужен и для ручных команд docker compose на сервере: без SITE_HOST они не запускаются.
tar cf - compose.vps.yml compose_gen.yml |
	"${SSH[@]}" "
	set -e
	mkdir -p app
	cd app
	tar xf - --no-same-owner
	echo 'SITE_HOST=$SITE_HOST' > .env
	docker compose -f compose.vps.yml pull
	docker compose -f compose.vps.yml up -d --no-build --remove-orphans
	docker image prune -f   # старые образы после обновления: экономит диск
"

# Ждём ответа по HTTPS: caddy должен получить сертификат, а Blender — запуститься
echo "== Жду $URL/limits …"
curl -fs -o /dev/null -m 5 --retry 40 --retry-delay 3 --retry-all-errors "$URL/limits" ||
	fail "gen не ответил за отведённое время. Логи: ssh -i ~/.ssh/beget_root root@$IP 'cd app && docker compose -f compose.vps.yml logs caddy gen'"

echo "Готово: $URL"
echo "Чтобы сайт ходил в этот gen: GEN_ORIGINS=$URL в php/.env.beget, затем scripts/deploy.beget.sh"

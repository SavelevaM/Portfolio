#!/usr/bin/env bash
# Прогнать на СЕРВЕРЕ под root (или через sudo bash deploy-user-setup.sh).
# Необязательно: DEPLOY_PUBLIC_KEY='ssh-ed25519 ...' bash deploy-user-setup.sh
set -euo pipefail

DEPLOY_PATH="/opt/projects-prod/portfolio-kishmish"
DOCKER_NETWORK="inside-net"

if [[ "$EUID" -ne 0 ]]; then
  echo "Запустите скрипт под root. Gруппа docker даёт административный доступ к серверу." >&2
  exit 1
fi

# rsync нужен на обеих сторонах для загрузки из GitHub Actions.
if ! command -v rsync >/dev/null; then
  if command -v dnf >/dev/null; then
    dnf install -y rsync
  elif command -v apt-get >/dev/null; then
    apt-get update
    apt-get install -y rsync
  else
    echo "Установите rsync и повторите запуск." >&2
    exit 1
  fi
fi
docker compose version

# 1. Пользователь deploy — создаём, если ещё нет
if id deploy &>/dev/null; then
  echo "Пользователь deploy уже существует — пропускаю создание."
else
  useradd -m -s /bin/bash deploy
  echo "Пользователь deploy создан."
fi

# 2. Права на запуск docker без sudo
if ! getent group docker &>/dev/null; then
  groupadd docker
fi
usermod -aG docker deploy
echo "deploy добавлен в группу docker."

# 3. Каталог проекта
mkdir -p "$DEPLOY_PATH"
chown -R deploy:deploy "$DEPLOY_PATH"
echo "Каталог $DEPLOY_PATH готов, владелец — deploy."

# 4. Внешняя docker-сеть, которую ждёт docker-compose.yaml
if ! docker network inspect "$DOCKER_NETWORK" &>/dev/null; then
  docker network create "$DOCKER_NETWORK"
  echo "Сеть $DOCKER_NETWORK создана."
else
  echo "Сеть $DOCKER_NETWORK уже существует."
fi

# 5. SSH-доступ для deploy. Существующие ключи сохраняются.
DEPLOY_HOME="$(getent passwd deploy | cut -d: -f6)"
install -d -m 700 -o deploy -g deploy "$DEPLOY_HOME/.ssh"
touch "$DEPLOY_HOME/.ssh/authorized_keys"
if [[ -n "${DEPLOY_PUBLIC_KEY:-}" ]]; then
  if ! grep -Fqx -- "restrict $DEPLOY_PUBLIC_KEY" "$DEPLOY_HOME/.ssh/authorized_keys"; then
    printf 'restrict %s\n' "$DEPLOY_PUBLIC_KEY" >> "$DEPLOY_HOME/.ssh/authorized_keys"
  fi
fi
chmod 600 "$DEPLOY_HOME/.ssh/authorized_keys"
chown -R deploy:deploy "$DEPLOY_HOME/.ssh"
# SELinux на CentOS требует корректных контекстов для authorized_keys.
if command -v restorecon >/dev/null; then
  restorecon -RF "$DEPLOY_HOME/.ssh"
fi

echo ""
echo "Готово. Осталось:"
echo "Проверьте вход новым ключом: ssh -i <PRIVATE_KEY> -p 6722 deploy@195.170.195.198 docker ps"
echo "В GitHub Actions задайте DEPLOY_USER, DEPLOY_HOST, DEPLOY_PORT, DEPLOY_PATH и DEPLOY_SSH_KEY."

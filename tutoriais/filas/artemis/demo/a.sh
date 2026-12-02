#!/usr/bin/env bash
# Atalho para a CLI do Artemis. Roda o comando DENTRO do contêiner,
# já com o usuário e a senha do arquivo .env.
#
# Uso:   ./demo/a.sh <comando> [argumentos...]
# Ex.:   ./demo/a.sh queue stat
#        ./demo/a.sh producer --destination queue://pedidos --message-count 10
#        ./demo/a.sh consumer --destination queue://pedidos --verbose
#        ./demo/a.sh browser  --destination queue://pedidos
set -euo pipefail

if [ $# -lt 1 ]; then
  sed -n '2,9p' "$0"
  exit 1
fi

cd "$(dirname "$0")/.."

if [ ! -f .env ]; then
  echo "Arquivo .env não encontrado. Rode: cp .env.example .env" >&2
  exit 1
fi
# Lê ARTEMIS_USER e ARTEMIS_PASSWORD do .env
set -a; . ./.env; set +a

COMANDO="$1"; shift

# Comandos de "queue" e "address" têm subcomando (ex.: queue stat, queue create)
if [ "$COMANDO" = "queue" ] || [ "$COMANDO" = "address" ]; then
  SUB="$1"; shift
  exec docker compose exec artemis /var/lib/artemis-instance/bin/artemis \
    "$COMANDO" "$SUB" --user "$ARTEMIS_USER" --password "$ARTEMIS_PASSWORD" "$@"
fi

exec docker compose exec artemis /var/lib/artemis-instance/bin/artemis \
  "$COMANDO" --user "$ARTEMIS_USER" --password "$ARTEMIS_PASSWORD" "$@"

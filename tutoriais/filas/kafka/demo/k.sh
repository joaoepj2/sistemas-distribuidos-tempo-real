#!/usr/bin/env bash
# Atalho para as ferramentas de linha de comando do Kafka.
# Roda a ferramenta DENTRO do contêiner kafka-1, já apontando para os 3 brokers.
#
# Uso:   ./demo/k.sh <ferramenta> [argumentos...]
# Ex.:   ./demo/k.sh topics --list
#        ./demo/k.sh topics --describe --topic pedidos
#        ./demo/k.sh consumer-groups --describe --group loja
#
# <ferramenta> é o nome do script sem o prefixo "kafka-" e sem ".sh"
# (topics -> kafka-topics.sh, console-consumer -> kafka-console-consumer.sh).
set -euo pipefail

if [ $# -lt 1 ]; then
  sed -n '2,10p' "$0"
  exit 1
fi

FERRAMENTA="$1"; shift
BOOTSTRAP="kafka-1:19092,kafka-2:19092,kafka-3:19092"

# -T desliga o terminal interativo quando a entrada vem de um pipe (ex.: seq | ./demo/k.sh ...)
if [ -t 0 ]; then TTY=""; else TTY="-T"; fi

cd "$(dirname "$0")/.."
exec docker compose exec $TTY kafka-1 \
  /opt/kafka/bin/kafka-"$FERRAMENTA".sh --bootstrap-server "$BOOTSTRAP" "$@"

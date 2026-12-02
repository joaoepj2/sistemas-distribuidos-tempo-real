#!/usr/bin/env bash
# Envia uma mensagem por segundo para o tópico "pedidos", com acks=all.
# Usado no ato 3 da demonstração: deixe rodando enquanto derruba brokers.
#
# Cada linha é "chave:valor". A chave é cliente-1, cliente-2 ou cliente-3,
# então mensagens do mesmo cliente sempre caem na mesma partição (ordem garantida).
#
# Uso:  ./demo/produtor-continuo.sh        (Ctrl+C para parar)
set -euo pipefail
cd "$(dirname "$0")/.."

i=1
while true; do
  echo "cliente-$(( (i % 3) + 1 )):pedido-$i $(date +%H:%M:%S)"
  echo "enviado: pedido-$i" >&2
  i=$((i + 1))
  sleep 1
done | ./demo/k.sh console-producer \
  --topic pedidos \
  --property parse.key=true \
  --property key.separator=: \
  --producer-property acks=all \
  --producer-property request.timeout.ms=5000 \
  --producer-property delivery.timeout.ms=10000

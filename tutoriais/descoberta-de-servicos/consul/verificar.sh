#!/usr/bin/env bash
# Rodar da pasta do tutorial. Devolve a sala A ao estado ligado mesmo em caso de erro.
set -eu
porta=$(docker compose port --protocol udp servidor 8600)
porta=${porta##*:}
consulta() {
  dig +time=1 +tries=1 +short @127.0.0.1 -p "$porta" painel.service.consul. A | sort
}
aguardar() {
  local esperado=$1 resultado tentativa
  for tentativa in {1..45}; do
    resultado=$(consulta)
    if [[ "$resultado" == "$esperado" ]]; then
      echo "$resultado"
      return 0
    fi
    sleep 1
  done
  echo "Tempo esgotado. Resposta obtida: ${resultado:-vazia}. Veja docker compose logs --tail=30." >&2
  return 1
}
ambas=$'172.29.74.11\n172.29.74.12'
echo "1. Inicialização e consulta DNS com as duas salas"
docker compose up -d
aguardar "$ambas"
echo "2. Parada da sala A e nova consulta DNS"
trap 'docker compose start sala-a >/dev/null' EXIT
docker compose stop sala-a
aguardar '172.29.74.12'
echo "3. A sala B ainda atende HTTP"
docker compose exec -T sala-b wget -qO- http://172.29.74.12:8080 | grep -Fx 'Sala B'
echo "4. Recuperação e consulta DNS"
docker compose start sala-a
aguardar "$ambas"
trap - EXIT
echo "Teste concluído: 2 → 1 → 2 endereços."

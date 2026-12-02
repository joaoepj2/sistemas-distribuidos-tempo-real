#!/bin/sh
# Cliente de demonstração: envia 1 requisição HTTP por segundo ao HAProxy
# e imprime o horário, o código HTTP e qual backend respondeu.
# Uso (a partir da pasta tutoriais/balanceamento/haproxy):
#   sh demo/testar-carga.sh
# ou apontando para outro endereço:
#   sh demo/testar-carga.sh http://192.168.0.10:8080

URL="${1:-http://localhost:8080}"

echo "Enviando requisições para $URL (Ctrl+C para encerrar)..."
echo "--------------------------------------------------------"

i=1
while true; do
    hora="$(date +%H:%M:%S)"
    resposta="$(curl -sS --max-time 2 -w ' [HTTP %{http_code}]' "$URL" 2>&1 || true)"
    resposta_limpa="$(printf '%s' "$resposta" | tr '\r\n' ' ')"
    printf "[%s] #%03d -> %s\n" "$hora" "$i" "$resposta_limpa"
    i=$((i + 1))
    sleep 1
done

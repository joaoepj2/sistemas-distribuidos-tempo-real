#!/bin/sh
set -eu

# Gera os arquivos de resposta deste backend dentro do volume nomeado,
# caso ainda não existam. Isso permite simular uma falha de aplicação
# (removendo /usr/share/nginx/html/health.txt) e restaurar tudo do zero
# com `docker compose down -v`.

SERVER_ID="${SERVER_ID:-web}"
HTML_DIR="/usr/share/nginx/html"

if [ ! -f "$HTML_DIR/index.txt" ]; then
    printf "Servidor: %s (hostname=%s)\n" "$SERVER_ID" "$(hostname)" > "$HTML_DIR/index.txt"
fi

if [ ! -f "$HTML_DIR/health.txt" ]; then
    printf "OK (%s)\n" "$SERVER_ID" > "$HTML_DIR/health.txt"
fi

exec nginx -g "daemon off;"

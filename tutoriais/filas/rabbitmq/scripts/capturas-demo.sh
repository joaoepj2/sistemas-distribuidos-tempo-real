#!/usr/bin/env bash
# Cenas de demonstracao com a saida VISIVEL no terminal; cada cena termina com um print real da tela.
SRC="$(cd "$(dirname "$0")" && pwd)"
IMG="$SRC/imagens"
mkdir -p ~/sdtr "$IMG" && cp -r "$SRC"/docker-compose.yml "$SRC"/.env.example "$SRC"/scripts "$SRC"/src ~/sdtr/ 2>/dev/null
cd ~/sdtr; [ -f .env ] || cp .env.example .env
export RABBIT_USER=sdtr RABBIT_PASS=sdtr_lab_123
shot(){ sleep 2; rm -f "$IMG/$1.png"; gnome-screenshot -f "$IMG/$1.png" >/dev/null 2>&1; }
run(){ printf '\n\033[1;32m$\033[0m %s\n' "$*"; eval "$*"; }
quiet(){ eval "$*" >/dev/null 2>&1; }
stopall(){ pkill -f 'net10.0/Consumer' 2>/dev/null; pkill -f 'src/Consumer' 2>/dev/null; sleep 2; pkill -9 -f 'net10.0/Consumer' 2>/dev/null; true; }
healthy(){ for _ in $(seq 1 60); do [ "$(docker inspect -f '{{.State.Health.Status}}' rabbitmq-sdtr 2>/dev/null)" = healthy ] && return; sleep 2; done; }
PROD='dotnet run -c Release --no-build --project src/Producer --'
CONS='dotnet run -c Release --no-build --project src/Consumer --'
purge(){ quiet "docker exec rabbitmq-sdtr rabbitmqctl -q purge_queue $1"; }

case "$1" in
keep) cp "$IMG/08-topic.png" "$IMG/erro-02-no-route.png"; cp "$IMG/09-roundrobin.png" "$IMG/erro-01-build-concorrente.png"; echo copiado;;
versoes) clear
  run "grep PRETTY_NAME /etc/os-release"; run "docker --version"; run "docker compose version"; run "dotnet --version"; run "git --version"
  shot 01-versoes;;
up) quiet "docker compose down -v"; clear
  run "cp .env.example .env"; run "docker compose up -d"
  shot 02-compose-up;;
ps) healthy; clear
  run "docker compose ps"
  shot 03-compose-healthy;;
build) quiet "rm -rf src/Producer/bin src/Producer/obj src/Consumer/bin src/Consumer/obj"; clear
  run "dotnet build src/Producer -c Release"; run "dotnet build src/Consumer -c Release"
  shot 05-build;;
setup) clear
  run "$PROD setup"
  run "docker exec rabbitmq-sdtr rabbitmqctl -q list_exchanges name type durable | grep sdtr"
  run "docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name durable messages"
  run "docker exec rabbitmq-sdtr rabbitmqctl -q list_bindings source_name destination_name routing_key | grep sdtr"
  shot 06-topologia;;
direct) purge q.pagamentos.aprovados; purge q.pagamentos.recusados; clear; export WORK_MS=300
  run "$CONS C q.pagamentos.aprovados &"; run "$CONS R q.pagamentos.recusados &"; sleep 9
  run "$PROD direct aprovado 'pagamento 100'"; run "$PROD direct recusado 'pagamento 200'"; run "$PROD direct aprovado 'pagamento 300'"
  sleep 5; shot 07-direct; stopall;;
topic) purge q.auditoria; purge q.estoque; purge q.pedidos.sp; clear; export WORK_MS=300
  run "$CONS auditoria q.auditoria &"; run "$CONS estoque q.estoque &"; run "$CONS sp q.pedidos.sp &"; sleep 10
  run "$PROD topic pedidos.novo.sp 'pedido SP'"; run "$PROD topic pedidos.novo.rj 'pedido RJ'"; run "$PROD topic estoque.baixa 'baixa item 9'"; run "$PROD topic estoque.baixa.urgente 'nao casa'"
  sleep 5; shot 08-topic; stopall;;
rr) stopall; purge tarefas; clear; export WORK_MS=1500
  run "$CONS A tarefas &"; run "$CONS B tarefas &"; sleep 9
  run "QTD=6 $PROD fila tarefa"; sleep 12; shot 09-roundrobin; stopall;;
desacopla) stopall; purge tarefas; clear; export WORK_MS=500
  run "QTD=3 $PROD fila 'enviada sem ninguem ouvindo'"
  run "docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages consumers | grep -E '^tarefas\b'"
  shot 10-fila-ready-terminal;;
desacopla2) clear; export WORK_MS=500
  run "$CONS D tarefas &"; sleep 12; shot 11-consumidor-tardio; stopall;;
nack) stopall; purge tarefas; purge tarefas.dlq; clear; export WORK_MS=1000
  run "$CONS A tarefas &"; run "$CONS B tarefas &"; sleep 9
  run "$PROD fila 'pedido [FALHA]'"; sleep 8
  run "docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages | grep -E '^tarefas'"
  shot 12-nack-dlq; stopall;;
crash) stopall; purge tarefas; clear; export WORK_MS=1000
  run "$CONS X tarefas &"; sleep 8
  run "$PROD fila 'pedido [CRASH]'"; sleep 4
  run "docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages consumers | grep -E '^tarefas\b'"
  run "$CONS Y tarefas &"; sleep 9; shot 13-reentrega; stopall;;
pendentes) stopall; purge tarefas; clear; export WORK_MS=300
  run "QTD=5 $PROD fila 'lote'"
  run "docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages consumers | grep -E '^tarefas\b'"
  run "$CONS Z tarefas &"; sleep 12; shot 14-pendentes; stopall;;
restart) stopall; purge tarefas; clear
  run "$PROD fila 'sobrevivente'"
  run "docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages | grep -E '^tarefas\b'"
  run "docker compose restart rabbitmq"; healthy; sleep 4
  run "docker compose ps"
  run "docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages | grep -E '^tarefas\b'"
  shot 15-broker-restart;;
mem) clear
  run "docker stats --no-stream rabbitmq-sdtr"
  run "docker images rabbitmq"
  run "free -m | head -2"
  shot 16-memoria;;
ui) stopall; purge tarefas; clear; export WORK_MS=1500
  (setsid nohup $CONS A tarefas >/tmp/ca.log 2>&1 &); (setsid nohup $CONS B tarefas >/tmp/cb.log 2>&1 &); sleep 10
  echo "Consumidores A e B ligados. Pode tirar os prints do painel.";;
limpeza) stopall; clear
  run "docker compose down -v"; run "docker ps -a"; run "docker volume ls"; run "docker network ls"
  shot 20-limpeza;;
*) echo "cena desconhecida: $1";;
esac

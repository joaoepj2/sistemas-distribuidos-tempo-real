#!/usr/bin/env bash
# Testes automatizados do tutorial. Roda do diretório do tutorial:  bash scripts/run-tests.sh
# Requisitos: docker compose, .NET SDK, curl, python3. Cada caso imprime PASS/FAIL e o script
# termina com código != 0 se algo falhar. Saída completa também em logs/run-tests.log.
set -u
cd "$(dirname "$0")/.."
mkdir -p logs
exec > >(tee logs/run-tests.log) 2>&1

[ -f .env ] || cp .env.example .env
set -a; . ./.env; set +a
export RABBIT_USER="$RABBITMQ_USER" RABBIT_PASS="$RABBITMQ_PASS"
API="http://127.0.0.1:15672/api"
CURL=(curl -s -u "$RABBITMQ_USER:$RABBITMQ_PASS")
FAILS=0
ok()   { echo "PASS  $*"; }
bad()  { echo "FAIL  $*"; FAILS=$((FAILS+1)); }
check(){ if [ "$2" = "$3" ]; then ok "$1 (=$3)"; else bad "$1 (esperado $2, obtido $3)"; fi; }
# Contagem EXATA de mensagens via rabbitmqctl (a API do painel atualiza só a cada ~5 s e daria número velho).
qmsgs(){ docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages 2>/dev/null | awk -v q="$1" '$1==q{print $2}'; }
qfield(){
  if [ "$2" = messages ]; then v=$(qmsgs "$1"); echo "${v:--1}"
  else "${CURL[@]}" "$API/queues/%2F/$1" | python3 -c "import sys,json;print(json.load(sys.stdin).get('$2',-1))"; fi; }
purge(){ docker exec rabbitmq-sdtr rabbitmqctl -q purge_queue "$1" >/dev/null 2>&1; }
waitq(){ # fila campo valor timeout
  for _ in $(seq 1 "${4:-30}"); do [ "$(qfield "$1" "$2")" = "$3" ] && return 0; sleep 1; done; return 1; }

# Encerra consumidores: SIGTERM (saida limpa) e, se nao sair em 3 s, SIGKILL.
stopc(){ kill -TERM "$@" 2>/dev/null; sleep 3; kill -KILL "$@" 2>/dev/null; wait "$@" 2>/dev/null; }

P="dotnet src/Producer/bin/Release/net10.0/Producer.dll"
C="dotnet src/Consumer/bin/Release/net10.0/Consumer.dll"

echo "== 0. Build =="
dotnet build src/Producer -c Release -nologo -v q && dotnet build src/Consumer -c Release -nologo -v q || { bad build; exit 1; }

echo "== 1. Broker saudavel =="
docker compose up -d
for _ in $(seq 1 60); do [ "$(docker inspect -f '{{.State.Health.Status}}' rabbitmq-sdtr 2>/dev/null)" = healthy ] && break; sleep 2; done
check "healthcheck do conteiner" healthy "$(docker inspect -f '{{.State.Health.Status}}' rabbitmq-sdtr)"
for _ in $(seq 1 30); do [ "$("${CURL[@]}" -o /dev/null -w '%{http_code}' "$API/overview")" = 200 ] && break; sleep 2; done
"${CURL[@]}" "$API/overview" | python3 -c "import sys,json;print('versao RabbitMQ:',json.load(sys.stdin)['rabbitmq_version'])"

echo "== 2. Topologia (exchanges, filas, bindings) =="
for _ in 1 2 3 4 5; do $P setup && break; echo "broker ainda subindo, tentando de novo..."; sleep 3; done
for q in tarefas tarefas.dlq q.pagamentos.aprovados q.pagamentos.recusados q.auditoria q.pedidos.sp q.estoque; do
  check "fila $q duravel" True "$(qfield $q durable)"
  purge $q   # começa limpa
done
nb=$("${CURL[@]}" "$API/exchanges/%2F/sdtr.topic/bindings/source" | python3 -c "import sys,json;print(len(json.load(sys.stdin)))")
check "bindings no exchange topic" 3 "$nb"

echo "== 3. Direct: roteamento por chave exata =="
$P direct aprovado "pagamento 100 OK"; $P direct aprovado "pagamento 200 OK"; $P direct recusado "pagamento 300 negado"
waitq q.pagamentos.aprovados messages 2 10; check "aprovados recebeu so 'aprovado'" 2 "$(qfield q.pagamentos.aprovados messages)"
check "recusados recebeu so 'recusado'" 1 "$(qfield q.pagamentos.recusados messages)"
out=$($P direct inexistente "sem rota" 2>&1); echo "$out" | grep -q "NAO ROTEAVEL" && ok "chave sem binding e devolvida (mandatory)" || bad "mensagem sem rota nao foi devolvida"

echo "== 4. Topic: padroes * e # =="
$P topic pedidos.novo.sp "pedido 1"      # auditoria (pedidos.#) + pedidos.sp (pedidos.*.sp)
$P topic pedidos.novo.rj "pedido 2"      # so auditoria
$P topic estoque.baixa   "baixa item 9"  # so estoque
$P topic estoque.baixa.urgente "x"       # ninguem (estoque.* = 1 palavra)
waitq q.auditoria messages 2 10; check "auditoria (pedidos.#)" 2 "$(qfield q.auditoria messages)"
check "pedidos.sp (pedidos.*.sp)" 1 "$(qfield q.pedidos.sp messages)"
check "estoque (estoque.*)" 1 "$(qfield q.estoque messages)"

echo "== 5. Desacoplamento: produtor termina, consumidor so liga depois =="
for q in q.pagamentos.aprovados q.pagamentos.recusados q.auditoria q.pedidos.sp q.estoque; do purge $q; done
$P direct aprovado "guardada sem consumidor"
check "mensagem espera na fila (produtor ja saiu)" 1 "$(qfield q.pagamentos.aprovados messages)"
WORK_MS=200 $C D q.pagamentos.aprovados > logs/consumer-D.log 2>&1 &
PD=$!
waitq q.pagamentos.aprovados messages 0 15 && ok "consumidor tardio recebeu e confirmou" || bad "consumidor tardio nao consumiu"
stopc $PD

echo "== 6. Round-robin com 2 consumidores (prefetch=1) =="
WORK_MS=1000 $C A tarefas > logs/consumer-A.log 2>&1 &
PA=$!
WORK_MS=1000 $C B tarefas > logs/consumer-B.log 2>&1 &
PB=$!
sleep 4
QTD=8 $P fila "tarefa" > logs/producer-rr.log
waitq tarefas messages 0 40 && sleep 2
na=$(grep -c " ACK " logs/consumer-A.log); nb=$(grep -c " ACK " logs/consumer-B.log)
echo "A confirmou $na, B confirmou $nb"
check "total confirmado" 8 $((na+nb))
[ "$na" -ge 3 ] && [ "$nb" -ge 3 ] && ok "distribuicao equilibrada (round-robin)" || bad "distribuicao desigual"
check "fila vazia apos ACKs" 0 "$(qfield tarefas messages)"

echo "== 7. NACK: 1a vez volta para a fila, 2a vai para a DLQ =="
$P fila "pedido [FALHA]"
waitq tarefas.dlq messages 1 30 && ok "mensagem rejeitada chegou na DLQ" || bad "DLQ vazia"
grep -h "FALHA" logs/consumer-A.log logs/consumer-B.log | grep -E "RECEBEU|NACK"
grep -h "FALHA" logs/consumer-A.log logs/consumer-B.log | grep -q "reentrega=True" && ok "houve reentrega antes da DLQ" || bad "sem reentrega"
check "tarefas vazia" 0 "$(qfield tarefas messages)"
stopc $PA $PB

echo "== 8. Consumidor cai no meio do processamento (sem ACK) =="
WORK_MS=1000 $C X tarefas > logs/consumer-X.log 2>&1 &     # este vai "morrer"
PX=$!
sleep 4
$P fila "pedido [CRASH]"
wait $PX 2>/dev/null; echo "consumidor X terminou com codigo $?"
sleep 1
check "mensagem nao confirmada voltou para a fila" 1 "$(qfield tarefas messages)"
WORK_MS=500 $C Y tarefas > logs/consumer-Y.log 2>&1 &
PY=$!
waitq tarefas messages 0 20 && ok "outro consumidor assumiu" || bad "mensagem nao foi reentregue"
sleep 1
grep -E "RECEBEU|ACK" logs/consumer-Y.log | grep CRASH
grep CRASH logs/consumer-Y.log | grep -q "reentrega=True" && ok "reentrega com Redelivered=true" || bad "flag de reentrega ausente"
stopc $PY

echo "== 9. Consumidores parados, mensagens acumulam e sao recuperadas =="
$P fila "acumulada"; QTD=4 $P fila "lote" >/dev/null
check "5 mensagens pendentes" 5 "$(qfield tarefas messages)"
WORK_MS=100 $C Z tarefas > logs/consumer-Z.log 2>&1 &
PZ=$!
waitq tarefas messages 0 20 && ok "consumidor que voltou recebeu tudo" || bad "pendentes nao consumidas"
check "ACKs de Z" 5 "$(grep -c ' ACK ' logs/consumer-Z.log)"
stopc $PZ

echo "== 10. Reinicio do broker com mensagens persistentes =="
$P fila "sobrevive ao restart" >/dev/null
$P direct aprovado "sobrevive ao restart 2" >/dev/null
check "antes: tarefas" 1 "$(qfield tarefas messages)"
docker restart rabbitmq-sdtr >/dev/null
for _ in $(seq 1 60); do [ "$(docker inspect -f '{{.State.Health.Status}}' rabbitmq-sdtr)" = healthy ] && break; sleep 2; done
sleep 3
check "depois do restart: tarefas" 1 "$(qfield tarefas messages)"
check "depois do restart: aprovados" 1 "$(qfield q.pagamentos.aprovados messages)"
WORK_MS=100 $C R tarefas > logs/consumer-R.log 2>&1 &
PR=$!
waitq tarefas messages 0 15 && ok "mensagem persistente entregue apos restart" || bad "mensagem perdida"
stopc $PR

echo
[ "$FAILS" -eq 0 ] && echo "RESULTADO: todos os testes passaram" || echo "RESULTADO: $FAILS falha(s)"
exit "$FAILS"

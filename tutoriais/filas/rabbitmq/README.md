# Tutorial: RabbitMQ (AMQP 0-9-1) com C#

> **Tema:** Filas · **Software:** RabbitMQ · **Cliente:** .NET (C#)
> **Testado em:** 02/12/2026 · Ubuntu 24.04.5 LTS (VM VirtualBox 7.2.22, 2 CPUs, 4 GB, em host Windows 11) · Docker 29.1.3 · Compose 2.40.3 · .NET SDK 10.0.115
> **Imagem:** `rabbitmq:4.3.8-management` (Erlang 27.3.4.20) · **Cliente .NET:** `RabbitMQ.Client 7.2.1`

Tutorial individual da disciplina *Sistemas Distribuídos e de Tempo Real*. Todas as imagens deste documento são **capturas reais** feitas durante a execução (as de terminal, dentro da VM; as do painel, no Firefox da VM) e todos os comandos foram executados exatamente como estão escritos. Os testes automatizados (`scripts/run-tests.sh`) terminam com **33 verificações PASS e 0 FAIL** (log em `logs/run-tests.log`).

---

## 1. Visão geral

**Problema que resolve:** comunicação **assíncrona e desacoplada** entre serviços. Quem envia (produtor) não precisa saber quem recebe (consumidor), nem se ele está no ar naquele momento. O RabbitMQ fica no meio, guarda as mensagens e as entrega quando houver quem as processe.

**Onde entra em um sistema distribuído:** entre serviços que trocam eventos ou tarefas. Exemplo: um sistema de pedidos publica "pedido criado" e os serviços de estoque, cobrança e e-mail reagem, cada um no seu ritmo.

**AMQP é um protocolo; RabbitMQ é uma implementação dele.** O ActiveMQ Artemis também fala AMQP, mas tem outro modelo interno de armazenamento. O Kafka não fala AMQP: usa um *log* particionado em que o consumidor controla o *offset* e a mensagem não some ao ser lida.

**Alternativas:** Kafka/Redpanda (reprocessar histórico, volume muito alto), NATS (mais leve), Pulsar, ActiveMQ Artemis.

**Quando não usar:** quando é preciso reler mensagens antigas (prefira Kafka) ou quando uma chamada síncrona simples resolve (gRPC/HTTP).

### Arquitetura da demonstração

```
                         ┌────────────────────── RabbitMQ (contêiner) ───────────────────────┐
                         │                                                                   │
 Produtor C#  ─────────► │ exchange padrão ──► fila "tarefas" ──┬──► Consumidor A (competem) │
 (dotnet run)            │                          │ (rejeitada) └──► Consumidor B            │
                         │                          └─► sdtr.dlx ─► fila "tarefas.dlq"      │
                         │                                                                   │
                         │ sdtr.direct ─(chave exata)─► q.pagamentos.aprovados ─► Consumidor C│
                         │             └──────────────► q.pagamentos.recusados ─► Consumidor R│
                         │ sdtr.topic ─(pedidos.#)────► q.auditoria                          │
                         │            ─(pedidos.*.sp)─► q.pedidos.sp                         │
                         │            ─(estoque.*)────► q.estoque                            │
                         └───────────────────────────────────────────────────────────────────┘
                              portas (somente 127.0.0.1): 5672 (AMQP) · 15672 (painel web)
```

---

## 2. Conceitos mínimos

| Termo | O que é |
|---|---|
| **Produtor / Consumidor** | Quem publica / quem recebe mensagens. |
| **Broker** | O servidor RabbitMQ que guarda e roteia mensagens. |
| **Exchange** | Recebe do produtor e decide para qual(is) fila(s) mandar. O exchange *padrão* roteia pelo **nome da fila**. |
| **Fila (queue)** | Buffer onde as mensagens esperam o consumidor. |
| **Binding** | Regra que liga um exchange a uma fila, com uma chave ou padrão. |
| **Routing key** | Texto que o produtor coloca na mensagem para o exchange rotear. |
| **ACK / NACK** | Consumidor confirma (ACK) ou rejeita (NACK) a mensagem. Só o ACK a apaga da fila. |
| **Redelivered** | Marca que o broker coloca numa mensagem que já foi entregue antes e voltou. |
| **DLX / DLQ** | *Dead-letter exchange* / fila para onde vão as mensagens rejeitadas sem reenfileirar. |
| **Durável / persistente** | Fila durável + mensagem persistente = sobrevivem ao reinício do broker. |
| **Prefetch** | Quantas mensagens sem ACK um consumidor pode ter "em mãos". Aqui `1`, para dividir o trabalho com justiça. |
| **Publisher confirm** | O broker avisa o produtor que recebeu (e gravou) a mensagem. |

**Tipos de exchange usados:**
- **direct:** entrega só se a chave for **exatamente igual** à do binding.
- **topic:** a chave tem palavras separadas por ponto (`pedidos.novo.sp`). No binding, `*` casa uma palavra e `#` casa zero ou mais.
- **fanout:** copia para todas as filas ligadas (usado só pela DLX).

---

## 3. Pré-requisitos

| Item | Detalhe |
|---|---|
| SO | Linux (referência deste tutorial), Windows 10/11 ou macOS |
| Docker | Docker Engine + plugin Compose (Linux) ou Docker Desktop (Windows/macOS) |
| .NET SDK | 10 (se o seu for 8 ou 9, troque `TargetFramework` nos `.csproj`) |
| Git | Para clonar o repositório |
| Memória | Broker ocioso: **≈ 100 MiB** medidos (limite do contêiner: 768 MiB). A VM de teste tinha 4 GB |
| Disco | Imagem do RabbitMQ: **393 MB** em disco (`docker images`) |

**Portas** (publicadas só em `127.0.0.1`, o broker não fica exposto à rede):

| Porta | Uso |
|---|---|
| 5672 | AMQP: clientes C# |
| 15672 | Painel web de administração |

Versões usadas nesta execução:

```bash
grep PRETTY_NAME /etc/os-release
docker --version
docker compose version
dotnet --version
git --version
```

![Ubuntu 24.04.5, Docker 29.1.3, Compose 2.40.3, .NET 10.0.115 e Git 2.43.0 na VM de teste](imagens/01-versoes.png)

*Figura 1: versões dos programas usados. Saída real do terminal da VM.*

Consumo medido com o broker em funcionamento (`docker stats`, imagem e memória da VM):

![docker stats: 101,6 MiB de 768 MiB; imagem com 393 MB em disco](imagens/16-memoria.png)

*Figura 2: o contêiner usa ≈ 101,6 MiB (13 % do teto de 768 MiB); a imagem ocupa 393 MB em disco.*

> **Linux:** seu usuário precisa estar no grupo `docker` (`sudo usermod -aG docker $USER`, depois abrir um novo terminal ou rodar `newgrp docker`). Sem isso aparece `permission denied` no socket do Docker.

---

## 4. Instalação (Docker Compose)

```bash
cd tutoriais/filas/rabbitmq
cp .env.example .env          # Windows PowerShell: Copy-Item .env.example .env
docker compose up -d
```

![docker compose up -d criando rede, volume e contêiner](imagens/02-compose-up.png)

*Figura 3: o Compose cria a rede `sdtr-net`, o volume `rabbitmq_data` e inicia o contêiner `rabbitmq-sdtr`.*

Confirme que o serviço ficou saudável (leva cerca de 30 s; antes aparece `starting`):

```bash
docker compose ps
```

![docker compose ps com o serviço rabbitmq healthy e as portas em 127.0.0.1](imagens/03-compose-healthy.png)

*Figura 4: `rabbitmq:4.3.8-management` com estado `healthy`; 5672 e 15672 publicadas só em `127.0.0.1`.*

Abra `http://localhost:15672` e entre com o usuário e a senha do `.env` (`sdtr` / `sdtr_lab_123`, credenciais de laboratório).

![Tela de login do painel de administração do RabbitMQ 4.3.8](imagens/04-login.png)

*Figura 5: tela de login do painel (Management UI) acessada pelo Firefox da VM.*

> **Windows/macOS:** o Docker Desktop precisa estar aberto antes do comando.

---

## 5. Configuração

### `docker-compose.yml` (pontos importantes)

| Trecho | Por que está aí |
|---|---|
| `image: rabbitmq:4.3.8-management` | Versão **fixa** (reprodutível), nunca `latest`. `-management` inclui o painel web. |
| `hostname: rabbit1` | O RabbitMQ guarda os dados em uma pasta com o nome do host. Sem fixá-lo, recriar o contêiner "perde" as filas. |
| `RABBITMQ_DEFAULT_USER/PASS` | O usuário `guest` só aceita conexão de localhost; usamos um usuário de laboratório vindo do `.env`. |
| `ports: 127.0.0.1:5672 / 15672` | Documenta e restringe as portas ao próprio computador. |
| `volumes: rabbitmq_data` | Volume nomeado: guarda as mensagens persistentes e sobrevive a `docker compose down` (sem `-v`). |
| `networks: sdtr-net` | Rede própria do tutorial. |
| `mem_limit: 768m` | Teto de memória do contêiner (uso medido: ≈ 100 MiB). |
| `healthcheck: check_port_connectivity` | Só marca `healthy` quando as portas AMQP e do painel estão abertas. Ver o erro 1 na seção 8. |

### `.env`
Guarda usuário e senha de laboratório (`.env.example` é versionado; o `.env` real não deve ir para o Git).

### Código C# (`src/`)

- `Shared/Topology.cs`: conexão (lê `RABBIT_HOST`, `RABBIT_PORT`, `RABBIT_USER`, `RABBIT_PASS`; padrões `127.0.0.1`, `5672`, `sdtr`, `sdtr_lab_123`) e **declaração idempotente da topologia**: 3 exchanges (`sdtr.direct`, `sdtr.topic`, `sdtr.dlx`), 7 filas duráveis e 6 bindings.
- `Producer/Program.cs`: publica com `Persistent = true`, `mandatory: true` e *publisher confirms*. Modos: `setup`, `fila`, `direct`, `topic`. `QTD=N` envia N mensagens.
- `Consumer/Program.cs`: **ACK manual** (`autoAck: false`) e `prefetch=1`. `WORK_MS` define o tempo de "processamento" (padrão 3000 ms). Marcadores no texto da mensagem provocam falhas de propósito: `[FALHA]` (NACK) e `[CRASH]` (o processo morre sem ACK).

Compile **uma vez** cada projeto (baixa o pacote NuGet e evita builds concorrentes, ver erro 3):

```bash
dotnet build src/Producer -c Release
dotnet build src/Consumer -c Release
```

![dotnet build dos projetos Producer e Consumer concluído sem erros](imagens/05-build.png)

*Figura 6: `Build succeeded`, 0 avisos e 0 erros nos dois projetos.*

---

## 6. Demonstração

Convenção: cada comando `dotnet run ... &` abaixo sobe um consumidor em segundo plano no **mesmo terminal** (nas capturas isso deixa tudo numa tela só; cada linha de log traz o nome do consumidor entre colchetes, como `[A]`). Se preferir, rode cada consumidor em um terminal próprio, sem o `&`. Atalhos usados:

```bash
PROD='dotnet run -c Release --no-build --project src/Producer --'
CONS='dotnet run -c Release --no-build --project src/Consumer --'
```

### 6.1 Topologia: exchanges, filas duráveis e bindings

```bash
$PROD setup
docker exec rabbitmq-sdtr rabbitmqctl -q list_exchanges name type durable | grep sdtr
docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name durable messages
docker exec rabbitmq-sdtr rabbitmqctl -q list_bindings source_name destination_name routing_key | grep sdtr
```

![Exchanges sdtr.direct, sdtr.dlx e sdtr.topic; sete filas duráveis; bindings](imagens/06-topologia.png)

*Figura 7: três exchanges (`direct`, `fanout`, `topic`), sete filas todas duráveis (`true`) e vazias, e os bindings: `aprovado`/`recusado` no direct, `pedidos.#`, `pedidos.*.sp`, `estoque.*` no topic e a DLQ ligada à DLX.*

O painel mostra a mesma topologia (aba **Exchanges**, com a marca `D` de durável):

![Aba Exchanges do painel listando sdtr.direct, sdtr.dlx e sdtr.topic](imagens/18-painel-exchanges.png)

*Figura 8: exchanges no painel web. Os `amq.*` são do próprio RabbitMQ; os `sdtr.*` são os nossos.*

### 6.2 Exchange direct (chave exata)

```bash
$CONS C q.pagamentos.aprovados &
$CONS R q.pagamentos.recusados &
$PROD direct aprovado 'pagamento 100'
$PROD direct recusado 'pagamento 200'
$PROD direct aprovado 'pagamento 300'
```

![Consumidor C recebe os pagamentos aprovados; consumidor R recebe o recusado](imagens/07-direct.png)

*Figura 9: as duas mensagens `aprovado` foram para o consumidor `[C]` e a `recusado` para o `[R]`; cada uma com `RECEBEU` e `ACK`.*

### 6.3 Exchange topic (padrões `*` e `#`)

```bash
$CONS auditoria q.auditoria &
$CONS estoque   q.estoque &
$CONS sp        q.pedidos.sp &
$PROD topic pedidos.novo.sp        'pedido SP'
$PROD topic pedidos.novo.rj        'pedido RJ'
$PROD topic estoque.baixa          'baixa item 9'
$PROD topic estoque.baixa.urgente  'nao casa'
```

![Roteamento por topic: auditoria e sp recebem SP; auditoria recebe RJ; estoque recebe baixa; a chave urgente não tem rota](imagens/08-topic.png)

*Figura 10: `pedidos.novo.sp` chega em `[auditoria]` (`pedidos.#`) **e** em `[sp]` (`pedidos.*.sp`); `pedidos.novo.rj` só na auditoria; `estoque.baixa` só em `[estoque]`. A chave `estoque.baixa.urgente` tem duas palavras depois de `estoque.`, não casa com `estoque.*` e o produtor imprime `NAO ROTEAVEL ... motivo=NO_ROUTE` (mensagem devolvida por ser `mandatory`).*

### 6.4 Fila de trabalho com vários consumidores (round-robin)

```bash
WORK_MS=1500 $CONS A tarefas &
WORK_MS=1500 $CONS B tarefas &
QTD=6 $PROD fila tarefa
```

![Seis mensagens divididas entre os consumidores A e B](imagens/09-roundrobin.png)

*Figura 11: com `prefetch=1`, cada consumidor só recebe a próxima mensagem depois do ACK da anterior. Resultado: B recebeu #1, #4, #5 e A recebeu #2, #3, #6; ninguém recebeu a mesma duas vezes. A divisão é "justa", não um alternar rígido: quem termina antes recebe mais cedo.*

### 6.5 Desacoplamento no tempo

O produtor envia **sem nenhum consumidor ligado** e termina. A fila guarda as mensagens:

```bash
QTD=3 $PROD fila 'enviada sem ninguem ouvindo'
docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages consumers | grep -E '^tarefas\b'
```

![Três mensagens aguardando na fila tarefas, com zero consumidores](imagens/10-fila-ready-terminal.png)

*Figura 12: `tarefas 3 0`: 3 mensagens e 0 consumidores. O produtor já terminou. (A linha `tarefas.dlq` aparece porque o `grep \b` também casa com o prefixo `tarefas.`.)*

Só agora um consumidor é ligado:

```bash
$CONS D tarefas &
```

![Consumidor D, ligado depois, recebe e confirma as três mensagens enviadas antes](imagens/11-consumidor-tardio.png)

*Figura 13: o consumidor `[D]` recebe as 3 mensagens que já estavam na fila, com `reentrega=False` (nunca foram entregues antes) e confirma cada uma.*

### 6.6 O painel de administração durante a demonstração

Com dois consumidores conectados (A e B) e a topologia criada:

![Visão geral do painel: 2 conexões, 2 canais, 11 exchanges, 7 filas, 2 consumidores](imagens/17-painel-overview.png)

*Figura 14: aba Overview: RabbitMQ 4.3.8 / Erlang 27.3.4.20, 2 conexões, 2 canais, 11 exchanges, 7 filas, 2 consumidores. O nó usa 129 MiB.*

![Aba Queues com as 7 filas duráveis; tarefas com marca DLX; tarefas.dlq com 1 mensagem](imagens/19-painel-filas.png)

*Figura 15: aba Queues. Todas têm `D` (durável); `tarefas` tem `DLX` (dead-letter exchange configurada); `tarefas.dlq` guarda 1 mensagem (a rejeitada do teste da seção 7.1).*

![Aba Connections com as conexões sdtr-consumer-A e sdtr-consumer-B](imagens/21-painel-conexoes.png)

*Figura 16: as duas conexões AMQP 0-9-1 dos consumidores, identificadas pelo nome que demos a cada conexão no código (`sdtr-consumer-A`, `sdtr-consumer-B`).*

![Detalhe da fila tarefas: durável, dead-letter-exchange sdtr.dlx, 2 consumidores](imagens/22-painel-fila-tarefas.png)

*Figura 17: detalhe da fila `tarefas`: `durable: true`, `x-dead-letter-exchange: sdtr.dlx`, 2 consumidores ativos.*

---

## 7. Verificação e teste de falhas

### 7.1 NACK, reentrega e DLQ

O texto `[FALHA]` faz o consumidor rejeitar a mensagem. Na **primeira** entrega ele dá NACK com `requeue=true` (volta para a fila); na **segunda** dá NACK com `requeue=false`, e o broker a envia para a *dead-letter queue*.

```bash
$CONS A tarefas &
$CONS B tarefas &
$PROD fila 'pedido [FALHA]'
docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages | grep -E '^tarefas'
```

![NACK com requeue, nova entrega com reentrega=True, NACK sem requeue e mensagem na tarefas.dlq](imagens/12-nack-dlq.png)

*Figura 18: `[A]` recebeu (`reentrega=False`), deu `NACK (requeue=true)`; a mensagem voltou e `[B]` a recebeu com `reentrega=True`, dando `NACK (requeue=false)`. No fim `tarefas` tem 0 e `tarefas.dlq` tem 1 mensagem.*

### 7.2 Consumidor cai no meio do processamento (sem ACK)

O texto `[CRASH]` faz o consumidor terminar o processo (`Environment.Exit(137)`) **depois de receber e antes de confirmar**. Depois sobe-se outro consumidor:

```bash
$CONS X tarefas &
$PROD fila 'pedido [CRASH]'          # X recebe e "morre" sem ACK
docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages consumers | grep -E '^tarefas\b'
$CONS Y tarefas &                     # consumidor que assume
```

![X recebe e cai sem ACK; a mensagem volta para a fila; Y a recebe com reentrega=True e confirma](imagens/13-reentrega.png)

*Figura 19: `[X]` imprime `SIMULANDO QUEDA`. A fila fica com 1 mensagem e 0 consumidores (a mensagem **voltou**, não foi perdida). `[Y]` a recebe com `reentrega=True` e dá ACK.*

**Por quê:** sem ACK o broker entende que o processamento não terminou e recoloca a mensagem na fila. É a garantia de entrega **"pelo menos uma vez"**: nada se perde, mas pode haver duplicata, então o consumidor deve tolerar repetição (ser idempotente).

### 7.3 Consumidores parados, mensagens acumulam, consumidor volta

```bash
QTD=5 $PROD fila 'lote'
docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages consumers | grep -E '^tarefas\b'
$CONS Z tarefas &
```

![Cinco mensagens pendentes e o consumidor Z que volta e confirma as cinco](imagens/14-pendentes.png)

*Figura 20: a fila acumulou 5 mensagens sem consumidor; quando `[Z]` volta, recebe `lote #1` a `#5` em ordem e confirma todas.*

### 7.4 Reinício do broker com mensagens persistentes

Com **todos os consumidores parados** (senão eles consomem a mensagem na hora):

```bash
$PROD fila 'sobrevivente'
docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages | grep -E '^tarefas\b'
docker compose restart rabbitmq
docker compose ps
docker exec rabbitmq-sdtr rabbitmqctl -q list_queues name messages | grep -E '^tarefas\b'
```

![A mensagem sobrevivente continua na fila tarefas depois do restart do contêiner](imagens/15-broker-restart.png)

*Figura 21: antes e depois do `docker compose restart`, `tarefas` continua com 1 mensagem: ela foi gravada em disco (fila durável + mensagem `Persistent`) no volume `rabbitmq_data`. (`tarefas.dlq 1` é a mensagem rejeitada da seção 7.1, também preservada.)*

> **Limitação honesta:** este ambiente tem **um único broker**, que é um ponto único de falha. Enquanto ele está fora, ninguém publica nem consome. Para alta disponibilidade seria preciso um cluster de 3 nós com *quorum queues*, fora do escopo deste tutorial.

### 7.5 Testes automatizados

`scripts/run-tests.sh` refaz tudo acima sem intervenção (sobe o ambiente do zero, compila, roda os cenários e confere os resultados):

```bash
bash scripts/run-tests.sh      # código de saída 0 = tudo passou
```

Resultado da última execução (`logs/run-tests.log`): **33 PASS, 0 FAIL**, entre eles: healthcheck `healthy`; 7 filas duráveis; 3 bindings no topic; roteamento direct (2/1) e mensagem sem rota devolvida; topic (2/1/1); mensagem guardada sem consumidor e entregue depois; round-robin com 8 mensagens (A confirmou 4, B confirmou 4); NACK → DLQ com reentrega; queda do consumidor com `Redelivered=true`; 5 mensagens pendentes recuperadas; persistência após restart. Logs individuais dos consumidores ficam em `logs/consumer-*.log`.

---

## 8. Problemas comuns

Erros que **aconteceram de verdade** durante a execução deste tutorial:

| # | Sintoma | Causa | Correção |
|---|---|---|---|
| 1 | Na primeira rodada dos testes, 17 verificações falharam com `BrokerUnreachableException` (`connection.start` nunca recebido) | O healthcheck inicial usava `rabbitmq-diagnostics ping`, que responde **antes** de o listener AMQP estar pronto: o contêiner ficava `healthy` cedo demais | Healthcheck trocado para `rabbitmq-diagnostics -q check_port_connectivity`; o script de teste também espera a API do painel e tenta o `setup` de novo |
| 2 | Contagem de mensagens "atrasada" nos testes (fila aparecia com valor antigo) | A API HTTP do painel atualiza estatísticas só a cada ~5 s | Contar com `rabbitmqctl list_queues` (exato) e esvaziar filas com `rabbitmqctl purge_queue` |
| 3 | `warning MSB3026: Could not copy ... being used by another process` ao rodar produtor e consumidores ao mesmo tempo | Cada `dotnet run` tenta compilar; vários em paralelo disputam os mesmos arquivos em `bin/` | Compilar uma vez (`dotnet build -c Release`) e usar `dotnet run -c Release --no-build` |
| 4 | Produtor terminava com `Unhandled exception ... PublishReturnException: 312 NO_ROUTE` ao publicar numa chave sem binding | Com `mandatory: true` + *publisher confirms*, o cliente 7.x **lança exceção** além de disparar o evento de retorno | `try/catch PublishReturnException` no produtor: imprime `NAO ROTEAVEL ...` e sai com código 3 |
| 5 | Um consumidor não encerrava depois de um restart do broker (o teste ficava esperando) | Provável efeito da recuperação automática de conexão do cliente (`AutomaticRecoveryEnabled`), que o mantém vivo; não investiguei a fundo | O consumidor trata SIGTERM/Ctrl+C; os testes encerram com SIGTERM e, se preciso, SIGKILL |
| 6 | `permission denied` ao falar com o socket do Docker (Linux) | Usuário fora do grupo `docker` | `sudo usermod -aG docker $USER` e abrir novo terminal (ou `newgrp docker`) |

![Aviso MSB3026 de builds concorrentes ao rodar vários dotnet run](imagens/erro-01-build-concorrente.png)

*Figura 22 (erro 3): o aviso `MSB3026` aparece quando vários `dotnet run` compilam ao mesmo tempo. A mesma tela mostra a divisão entre A e B funcionando.*

![Exceção PublishReturnException NO_ROUTE no produtor](imagens/erro-02-no-route.png)

*Figura 23 (erro 4): a exceção não tratada `PublishReturnException: 312 NO_ROUTE` ao publicar `estoque.baixa.urgente`, antes de o produtor passar a tratá-la.*

Erros **comuns nesse tipo de ambiente que não ocorreram** nesta execução (listados por serem conhecidos, não por terem sido reproduzidos):

| Sintoma | Causa provável | Correção |
|---|---|---|
| `cannot connect to the Docker daemon` | Docker (Desktop) fechado | Inicie o Docker e aguarde |
| `ACCESS_REFUSED` com usuário `guest` | `guest` só funciona em localhost | Use o usuário do `.env` |
| `port is already allocated` (5672/15672) | Outro serviço usando a porta | Pare-o ou mude o mapeamento (`"127.0.0.1:5673:5672"`) |
| Mensagem `direct`/`topic` enviada e nunca chegou | Sem binding para a chave | Rode `$PROD setup` (cria a topologia) antes de publicar |
| `NETSDK1045` | SDK mais antigo que o `TargetFramework` | Edite o `.csproj` para a versão do seu SDK |

> **Nota sobre o ambiente de teste:** a VM VirtualBox travou várias vezes (tela parada) com 4 CPUs/7 GB e paravirtualização padrão; estabilizou com 2 CPUs/4 GB e paravirtualização desligada. É um detalhe do laboratório, não do RabbitMQ.

---

## 9. Limpeza

```bash
docker compose down -v        # remove contêiner, rede E o volume (apaga todas as mensagens)
docker image rm rabbitmq:4.3.8-management    # opcional: remove a imagem (393 MB)
```

Confira que nada de `rabbitmq-sdtr` sobrou:

```bash
docker ps -a
docker volume ls
docker network ls
```

Para **recomeçar do zero** durante os testes: `docker compose down -v && docker compose up -d`.

---

## 10. Referências

- Documentação do RabbitMQ (versão consultada: 4.3): https://www.rabbitmq.com/docs
- Tutoriais oficiais para .NET: https://www.rabbitmq.com/tutorials
- Guia da API do cliente .NET: https://www.rabbitmq.com/client-libraries/dotnet-api-guide
- Confirmações do produtor: https://www.rabbitmq.com/docs/confirms
- Dead letter exchanges: https://www.rabbitmq.com/docs/dlx
- Imagem Docker oficial: https://hub.docker.com/_/rabbitmq
- Pacote `RabbitMQ.Client` 7.2.1: https://www.nuget.org/packages/RabbitMQ.Client/7.2.1

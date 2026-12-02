# Redpanda: log distribuído compatível com Kafka, com 3 nós

Tutorial da disciplina de Sistemas Distribuídos e de Tempo Real. Reserva do tema: [issue #53](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/issues/53).

|                           |                                                                                                                                             |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| **Software**              | Redpanda v24.2.7 (imagem `redpandadata/redpanda:v24.2.7`) e Redpanda Console v2.7.2                                                         |
| **Problema distribuído**  | Comunicação assíncrona e desacoplada, com mensagens guardadas e replicadas por Raft                                                         |
| **Nós**                   | 3 nós Redpanda + 1 painel web (4 contêineres)                                                                                               |
| **Tempo de demonstração** | 15 minutos ([roteiro-demo.md](roteiro-demo.md))                                                                                             |
| **Testado em**            | Windows 11, Docker Desktop 4.xx (Docker 27.x): data, sistema operacional, versão do Docker                                                  |
| **Autor(a)**              | Igor Kendi Yochimura: nome ([@igorkendi](https://github.com/igorkendi))                                                                     |
| **Tutoriais irmãos**      | [Apache Kafka](../kafka/README.md) (a implementação original da API) e [ActiveMQ Artemis](../activemq-artemis/README.md) (fila tradicional) |

---

## 1. Visão geral

### Que problema o Redpanda resolve

O Redpanda resolve o mesmo problema do Kafka: um **log distribuído** onde serviços publicam eventos e outros serviços os consomem no próprio ritmo, sem precisar estar no ar ao mesmo tempo. A mensagem não some quando é lida; cada consumidor guarda o **offset** onde parou, e é possível reler o passado.

A diferença está na implementação. O Redpanda **fala o protocolo do Kafka** (qualquer cliente Kafka funciona sem mudar uma linha), mas:

- é **um único binário em C++**, sem JVM e sem ZooKeeper;
- usa **Raft em cada partição**: o líder de uma partição só confirma a escrita quando a maioria das réplicas a gravou;
- já vem com a ferramenta `rpk`, que cria tópicos, produz, consome e mostra a saúde do cluster.

A diretriz da disciplina pede "o mesmo teste do Kafka, comparando a facilidade de instalação". Por isso este tutorial usa o **mesmo cenário** do [tutorial do Kafka](../kafka/README.md): tópico `pedidos`, 3 partições, 3 réplicas, grupo `loja`, e as mesmas falhas.

### Arquitetura da demonstração

```mermaid
flowchart LR
    P[Produtor<br/>rpk topic produce] --> R0

    subgraph Cluster [Cluster Redpanda - rede sdtr-redpanda]
        R0[redpanda-0<br/>:19092]
        R1[redpanda-1<br/>:19093]
        R2[redpanda-2<br/>:19094]
        R0 <-. Raft por partição .-> R1
        R1 <-. Raft por partição .-> R2
        R0 <-. Raft por partição .-> R2
    end

    R0 --> CA[Consumidor A<br/>grupo loja]
    R1 --> CB[Consumidor B<br/>grupo loja]
    UI[Console web<br/>:8080] -. observa .-> R0
    T[Colegas pelo navegador] --> UI
```

### Alternativas e quando não usar

| Opção                                                           | Quando faz sentido                                                                   |
| --------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| **Redpanda** (este tutorial)                                    | Quer a API do Kafka com instalação simples, menos memória e latência mais previsível |
| [**Apache Kafka**](../kafka/README.md)                          | Ecossistema maior (Kafka Connect, Streams), projeto da Apache com governança aberta  |
| [**ActiveMQ Artemis**](../activemq-artemis/README.md), RabbitMQ | Fila de tarefas: cada mensagem é processada uma vez e removida                       |
| NATS                                                            | Baixa latência, sem necessidade de guardar histórico                                 |

**Quando não usar:** se a empresa depende de recursos do ecossistema Kafka que o Redpanda não implementa, ou se a licença importa: o núcleo do Redpanda usa a licença BSL (código-fonte disponível, mas não é software livre no sentido da OSI), enquanto o Kafka é Apache 2.0. Para filas de tarefas simples, ele é mais do que o necessário.

---

## 2. Conceitos mínimos

| Termo                     | Significado                                                                                                  |
| ------------------------- | ------------------------------------------------------------------------------------------------------------ |
| **Nó (broker)**           | Processo Redpanda. Guarda partições e atende clientes                                                        |
| **Tópico**                | Nome lógico de um fluxo de mensagens (aqui, `pedidos`)                                                       |
| **Partição**              | Pedaço do tópico; log só de acréscimo, com ordem garantida dentro dele                                       |
| **Offset**                | Posição da mensagem na partição. O consumidor guarda onde parou                                              |
| **Grupo de consumidores** | Consumidores com o mesmo nome de grupo dividem as partições entre si                                         |
| **Raft**                  | Algoritmo de consenso. Cada partição é um grupo Raft: um líder e seguidores; escrita confirmada pela maioria |
| **Seed**                  | Endereço de um nó já existente, usado por um nó novo para entrar no cluster                                  |
| **rpk**                   | CLI do Redpanda: administra o cluster, produz e consome                                                      |

---

## 3. Pré-requisitos

| Item                | Versão / valor                                                                                                  |
| ------------------- | --------------------------------------------------------------------------------------------------------------- |
| Sistema operacional | Linux (referência). macOS e Windows com Docker Desktop funcionam; no Windows, use Git Bash ou WSL para o script |
| Docker Engine       | 24 ou superior                                                                                                  |
| Docker Compose      | v2 (comando `docker compose`)                                                                                   |
| Memória livre       | **~1,8 GB** (3 nós x 512 MB + Console ~100 MB)                                                                  |
| Disco               | ~1 GB (imagens de ~600 MB no total + dados)                                                                     |
| CPU                 | 1 núcleo por nó (`--smp=1`)                                                                                     |

### Portas expostas

| Porta no host | Contêiner        | Uso                                |
| ------------- | ---------------- | ---------------------------------- |
| 19092         | redpanda-0:19092 | API Kafka para clientes externos   |
| 19093         | redpanda-1:19093 | API Kafka para clientes externos   |
| 19094         | redpanda-2:19094 | API Kafka para clientes externos   |
| 19644         | redpanda-0:9644  | Admin API (HTTP), saúde e métricas |
| 8080          | console:8080     | Redpanda Console (painel web)      |

As portas 9092 (Kafka interno) e 33145 (RPC/Raft entre nós) só existem na rede `sdtr-redpanda`.

---

## 4. Instalação

### Estrutura da pasta

```
tutoriais/filas/redpanda/
├── README.md                  # este tutorial
├── docker-compose.yml         # 3 nós + Console
├── .env.example               # versões, IP anunciado, memória
├── roteiro-demo.md            # roteiro de 15 minutos
├── demo/
│   └── produtor-continuo.sh   # envia 1 mensagem por segundo (ato 3)
└── imagens/
```

### Subir o ambiente

```bash
cd tutoriais/filas/redpanda
cp .env.example .env
docker compose pull          # plano B: baixar em casa
chmod +x demo/*.sh
docker compose up -d
```

### Verificar

```bash
docker compose ps
```

Saída esperada (em ~20 s; mais rápido que o Kafka, que precisa subir 3 JVMs):

```
NAME               IMAGE                            ...  STATUS
redpanda-0         redpandadata/redpanda:v24.2.7    ...  Up (healthy)
redpanda-1         redpandadata/redpanda:v24.2.7    ...  Up (healthy)
redpanda-2         redpandadata/redpanda:v24.2.7    ...  Up (healthy)
redpanda-console   redpandadata/console:v2.7.2      ...  Up
```

```bash
docker compose exec redpanda-0 rpk cluster health
```

```
CLUSTER HEALTH OVERVIEW
=======================
Healthy:                          true
Unhealthy reasons:                []
Controller ID:                    0
All nodes:                        [0 1 2]
Nodes down:                       []
Leaderless partitions (0):        []
Under-replicated partitions (0):  []
```

Abra também o painel: <http://localhost:8080>.

### Reiniciar do zero

```bash
docker compose down -v && docker compose up -d
```

---

## 5. Configuração

O Redpanda é configurado pelos parâmetros do `redpanda start`, no `command:` de cada nó.

### `.env.example`

| Variável                          | Para que serve                                                                                            |
| --------------------------------- | --------------------------------------------------------------------------------------------------------- |
| `REDPANDA_IMAGE`, `CONSOLE_IMAGE` | Versões fixas das imagens                                                                                 |
| `HOST_IP`                         | Endereço anunciado para clientes fora do Docker. `localhost` para uso local; o IP da máquina para colegas |
| `REDPANDA_MEMORY`                 | Memória de cada nó. O Redpanda reserva a memória toda no início (não cresce depois)                       |

### Endereços: o mesmo problema do Kafka

```yaml
- --kafka-addr=internal://0.0.0.0:9092,external://0.0.0.0:19092
- --advertise-kafka-addr=internal://redpanda-0:9092,external://${HOST_IP}:19092
```

Como no Kafka, o cliente conecta em um nó, recebe a lista de nós e depois fala **direto com o líder de cada partição** pelo endereço **anunciado**. Por isso há dois listeners: `internal` para quem está na rede Docker (o Console, o `rpk` dentro dos contêineres) e `external` para o seu terminal e os notebooks dos colegas.

### Formação do cluster

```yaml
- --rpc-addr=redpanda-1:33145
- --seeds=redpanda-0:33145
```

A porta 33145 é a do RPC interno, por onde passam as mensagens do Raft. O `redpanda-0` não tem `--seeds`: ele forma o cluster. Os outros dois usam o `redpanda-0` como semente para entrar. Depois de formado, o cluster não depende mais do nó 0: qualquer nó pode ser o **controller**.

### Recursos

```yaml
- --mode=dev-container # ajustes de laboratório (desliga checagens de disco e de CPU dedicada)
- --smp=1 # 1 núcleo por nó
- --memory=512M # memória total do nó
- --reserve-memory=0M # não reservar memória extra para o sistema
```

O Redpanda usa um modelo de "uma thread por núcleo" (framework Seastar). Em produção ele espera CPUs e disco dedicados; o `dev-container` relaxa isso para caber num notebook.

### Console

O serviço `console` recebe a configuração numa variável (`CONSOLE_CONFIG_FILE`) e a grava em `/tmp/config.yml` ao iniciar. Ele lista os 3 nós, então continua funcionando se um deles cair.

### Comparação de instalação com o Kafka

|                                       | [Kafka](../kafka/README.md)   | Redpanda                                |
| ------------------------------------- | ----------------------------- | --------------------------------------- |
| Processo                              | JVM                           | Binário nativo C++                      |
| Coordenação                           | KRaft (quórum de controllers) | Raft em cada partição + controller Raft |
| Variáveis de configuração no Compose  | ~20 por broker                | ~10 parâmetros por nó                   |
| Tempo até `healthy` (medir!)          | ~60                           | ~20                                     |
| Memória total medida (`docker stats`) | ~1,9 GB                       | ~1,2 GB                                 |
| Painel web                            | Não incluso                   | Console incluso                         |

> **PREENCHER:** meçam com `docker stats --no-stream` e com um cronômetro no `docker compose up -d` dos dois tutoriais.

---

## 6. Demonstração

Roteiro cronometrado em [roteiro-demo.md](roteiro-demo.md). Para encurtar os comandos:

```bash
alias rpk='docker compose exec redpanda-0 rpk'
```

```bash
# Nós do cluster (o * marca o controller)
rpk cluster info

# Criar o tópico: 3 partições, 3 réplicas
rpk topic create pedidos -p 3 -r 3
# TOPIC    STATUS
# pedidos  OK

# Líder e réplicas de cada partição
rpk topic describe pedidos -p
```

**T2 e T3: dois consumidores no mesmo grupo** (`%p` = partição, `%o` = offset, `%k` = chave, `%v` = valor):

```bash
docker compose exec redpanda-0 rpk topic consume pedidos -g loja -f 'partição %p | offset %o | %k: %v\n'
```

**T1: produzir com chave** (formato `chave valor`, Ctrl+C para sair):

```bash
rpk topic produce pedidos -f '%k %v\n'
cliente-1 pizza
cliente-2 suco
cliente-1 sorvete
```

`cliente-1` sempre cai na mesma partição e no mesmo consumidor.

```bash
# Membros do grupo, partições atribuídas e LAG
rpk group describe loja

# Outro grupo lê tudo do começo
rpk topic consume pedidos -g auditoria -o start

# Reler por offset: 3 mensagens da partição 0, a partir do offset 0
rpk topic consume pedidos -p 0 -o 0 -n 3
```

### Participação da turma

Duas opções, da mais fácil para a mais técnica:

1. **Pelo navegador:** os colegas abrem `http://<IP-DO-APRESENTADOR>:8080`, entram em **Topics → pedidos → Actions → Produce Record** e enviam uma mensagem com a chave igual ao próprio nome.
2. **Pelo terminal, com qualquer cliente Kafka:** com `HOST_IP` configurado antes do `up`, o colega usa até a imagem do Kafka, o que prova a compatibilidade de API:

```bash
docker run --rm -it apache/kafka:3.9.0 /opt/kafka/bin/kafka-console-producer.sh \
  --bootstrap-server <IP-DO-APRESENTADOR>:19092 --topic pedidos
```

---

## 7. Verificação e teste de falhas

### Verificar a replicação

```bash
rpk topic describe pedidos -p
```

Cada partição deve listar 3 nós em `REPLICAS`.

### Teste de falha 1: um consumidor cai

Pare o T3 com Ctrl+C e rode `rpk group describe loja`: o consumidor restante assume todas as partições. Pare também o T2, envie 5 mensagens e abra o T2 de novo: ele recebe as 5 pendentes (**desacoplamento no tempo**).

### Teste de falha 2: um nó cai (o cluster continua)

```bash
# T4: produtor contínuo
./demo/produtor-continuo.sh

# T1
docker compose stop redpanda-2
rpk cluster health
rpk topic describe pedidos -p
```

Resultado esperado:

- `Healthy: false`, `Nodes down: [2]` e partições em `Under-replicated partitions`;
- as partições que eram lideradas pelo nó 2 elegem **novo líder** (Raft: 2 de 3 é maioria);
- o produtor contínuo **não para**.

### Teste de falha 3: dois nós caem (sem maioria, sem escrita)

```bash
docker compose stop redpanda-1
```

Resultado esperado: em até ~10 s o produtor contínuo mostra erros de timeout. Com 1 de 3 réplicas, nenhuma partição tem **maioria** para eleger líder ou confirmar escrita. Como o Kafka, o Redpanda prefere **consistência** a disponibilidade, mas aqui a regra vem direto do Raft, e não de um parâmetro como `min.insync.replicas`.

### Recuperação

```bash
docker compose start redpanda-1 redpanda-2
rpk cluster health        # Healthy: true depois de alguns segundos
```

Os nós que voltaram recebem do líder o que perderam.

---

## 8. Problemas comuns

| Sintoma                                             | Causa                                                   | Correção                                                      |
| --------------------------------------------------- | ------------------------------------------------------- | ------------------------------------------------------------- |
| Log com `Could not setup Async I/O` ou `aio-max-nr` | Limite do kernel Linux para E/S assíncrona              | `sudo sysctl -w fs.aio-max-nr=1048576`                        |
| Nó sai com `Exited (137)`                           | Falta de memória                                        | Reduza `REDPANDA_MEMORY` para `384M` no `.env`                |
| Colega conecta e depois dá timeout                  | `HOST_IP` errado                                        | Use o IP da máquina e `docker compose up -d --force-recreate` |
| Console mostra "Unable to connect"                  | Console subiu antes do cluster estar pronto             | `docker compose restart console`                              |
| `rpk: command not found` no host                    | O `rpk` está dentro do contêiner                        | Use o `alias` da seção 6                                      |
| `TOPIC_ALREADY_EXISTS`                              | Tópico criado em um ensaio anterior                     | `rpk topic delete pedidos` ou `docker compose down -v`        |
| Healthcheck `unhealthy` durante o teste de falhas   | Esperado: os nós que ficaram não alcançam os derrubados | Some ao religar os nós                                        |

> **PREENCHER:** Nenhum erro além dos listados acima no teste de 03/12/2026

---

## 9. Limpeza

```bash
docker compose down -v --remove-orphans

# Opcional: remover as imagens
docker rmi redpandadata/redpanda:v24.2.7 redpandadata/console:v2.7.2

# Conferir
docker ps -a --filter name=redpanda
docker volume ls --filter name=sdtr-redpanda
docker network ls --filter name=sdtr-redpanda
```

---

## 10. Referências

Versões consultadas: Redpanda v24.2, Redpanda Console v2.7.

- [Documentação do Redpanda](https://docs.redpanda.com/)
- [Quickstart com Docker Compose](https://docs.redpanda.com/current/get-started/quick-start/)
- [Referência do `rpk`](https://docs.redpanda.com/current/reference/rpk/)
- [Como o Redpanda usa Raft](https://docs.redpanda.com/current/get-started/architecture/)
- Ongaro e Ousterhout, _In Search of an Understandable Consensus Algorithm_ (artigo do Raft, 2014)

### Para ir além

- Tiered Storage (segmentos antigos em armazenamento de objetos, como o MinIO)
- Schema Registry e HTTP Proxy, que já vêm no mesmo binário
- `rpk container start -n 3`: sobe um cluster de 3 nós com um comando, sem Compose

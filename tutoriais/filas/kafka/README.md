# Apache Kafka em modo KRaft: log distribuído com 3 brokers

Tutorial da disciplina de Sistemas Distribuídos e de Tempo Real. Reserva do tema: [issue #NÚMERO](https://github.com/frederick2202/sistemas-distribuidos-tempo-real).

| | |
| --- | --- |
| **Software** | Apache Kafka 3.9.0 (imagem oficial `apache/kafka:3.9.0`), modo KRaft, sem ZooKeeper |
| **Problema distribuído** | Comunicação assíncrona e desacoplada entre serviços, com mensagens guardadas e replicadas |
| **Nós** | 3 brokers, cada um também controller do Raft (3 contêineres) |
| **Tempo de demonstração** | 15 minutos ([roteiro-demo.md](roteiro-demo.md)) |
| **Testado em** | PREENCHER: data, sistema operacional, versão do Docker |
| **Autor(a)** | PREENCHER: Frederico Arantes ([@usuario](https://github.com/frederick2202)) |
| **Tutoriais irmãos** | [Redpanda](../redpanda/README.md) (mesma API, outra implementação) e [ActiveMQ Artemis](../activemq-artemis/README.md) (fila tradicional) |

---

## 1. Visão geral

### Que problema o Kafka resolve

Quando um serviço chama outro diretamente (HTTP, gRPC), os dois precisam estar no ar **ao mesmo tempo**. Se o serviço de estoque cair, o serviço de pedidos trava junto. O Kafka coloca um **log distribuído** no meio: quem produz escreve no log e segue a vida; quem consome lê no seu ritmo, mesmo que estivesse fora do ar no momento da escrita.

Diferente de uma fila tradicional (RabbitMQ, Artemis), **o Kafka não apaga a mensagem quando alguém a lê**. Ela fica no log pelo tempo de retenção (7 dias por padrão), e cada consumidor guarda só a **posição (offset)** onde parou. Isso permite:

- vários grupos de consumidores lendo o mesmo dado, cada um no seu ritmo;
- **reler** o passado (reprocessar, auditar, recuperar de um bug);
- escalar horizontalmente dividindo o tópico em **partições**.

O lado distribuído: cada partição tem **cópias (réplicas)** em brokers diferentes. Se um broker cai, outra réplica vira líder e ninguém perde mensagem. Desde o Kafka 3.3 os metadados do cluster são mantidos por **Raft** entre os próprios brokers (modo **KRaft**), sem precisar de um ZooKeeper separado. No Kafka 4.0 o ZooKeeper foi removido de vez.

### Arquitetura da demonstração

```mermaid
flowchart LR
    P[Produtor<br/>demo/produtor-continuo.sh] -- "acks=all" --> K1

    subgraph Cluster [Cluster KRaft - rede sdtr-kafka]
        K1[kafka-1<br/>broker + controller<br/>:29092]
        K2[kafka-2<br/>broker + controller<br/>:29093]
        K3[kafka-3<br/>broker + controller<br/>:29094]
        K1 <-. Raft: metadados .-> K2
        K2 <-. Raft: metadados .-> K3
        K1 <-. Raft: metadados .-> K3
    end

    K1 --> CA[Consumidor A<br/>grupo loja]
    K2 --> CB[Consumidor B<br/>grupo loja]
    K3 --> AU[Consumidor<br/>grupo auditoria]
```

O tópico `pedidos` tem **3 partições** e **fator de replicação 3**: cada partição tem um líder em um broker e cópias nos outros dois. Os consumidores do grupo `loja` **dividem** as partições entre si; o grupo `auditoria` recebe **tudo de novo**, de forma independente.

### Alternativas e quando não usar

| Opção | Quando faz sentido |
| --- | --- |
| **Kafka** (este tutorial) | Volume alto, vários consumidores do mesmo dado, necessidade de reler o histórico (event sourcing, pipelines de dados) |
| [**Redpanda**](../redpanda/README.md) | Mesma API do Kafka, um binário em C++ sem JVM: mais leve para subir e operar |
| [**ActiveMQ Artemis**](../activemq-artemis/README.md), RabbitMQ | Fila de tarefas clássica: cada mensagem é processada uma vez e some; roteamento flexível |
| NATS | Mensageria leve, baixa latência, quando não é preciso guardar histórico |

**Quando não usar:** para poucas mensagens por segundo e uma fila simples de tarefas, o Kafka é pesado demais (JVM, 3 brokers, ~2 GB de RAM). Também não é bom quando cada mensagem precisa de roteamento complexo ou de prioridade: isso é terreno de filas AMQP.

---

## 2. Conceitos mínimos

| Termo | Significado |
| --- | --- |
| **Broker** | Servidor Kafka. Guarda as partições e atende produtores e consumidores |
| **Tópico** | Nome lógico de um fluxo de mensagens (aqui, `pedidos`) |
| **Partição** | Pedaço de um tópico. É um log só de acréscimo (append-only), com ordem garantida **dentro** dela |
| **Offset** | Posição de uma mensagem dentro da partição (0, 1, 2...). O consumidor guarda onde parou |
| **Chave** | Campo opcional da mensagem. Mesma chave → mesma partição → ordem garantida para aquela chave |
| **Grupo de consumidores** | Consumidores com o mesmo `group.id` dividem as partições. Cada partição vai para um só membro do grupo |
| **Réplica / ISR** | Cópia de uma partição em outro broker. ISR (*in-sync replicas*) são as réplicas em dia com o líder |
| **KRaft** | Modo em que os próprios brokers elegem um controller por Raft para guardar os metadados do cluster |

---

## 3. Pré-requisitos

| Item | Versão / valor |
| --- | --- |
| Sistema operacional | Linux (referência). macOS e Windows com Docker Desktop funcionam; no Windows, rode os scripts no Git Bash ou WSL |
| Docker Engine | 24 ou superior |
| Docker Compose | v2 (comando `docker compose`, com espaço) |
| Memória livre | **~2 GB** (3 brokers com 512 MB de heap cada, mais o sistema) |
| Disco | ~1 GB (imagem de ~400 MB + dados) |

### Portas expostas

| Porta no host | Contêiner | Uso |
| --- | --- | --- |
| 29092 | kafka-1:9092 | Clientes fora do Docker (listener EXTERNO) |
| 29093 | kafka-2:9092 | Clientes fora do Docker |
| 29094 | kafka-3:9092 | Clientes fora do Docker |

As portas 19092 (INTERNO) e 9093 (CONTROLLER) só existem dentro da rede `sdtr-kafka` e não são publicadas no host.

---

## 4. Instalação

### Estrutura da pasta

```
tutoriais/filas/kafka/
├── README.md                  # este tutorial
├── docker-compose.yml         # os 3 brokers
├── .env.example               # versões, ID do cluster, IP anunciado, memória
├── roteiro-demo.md            # roteiro de 15 minutos
├── demo/
│   ├── k.sh                   # atalho para as ferramentas do Kafka
│   └── produtor-continuo.sh   # envia 1 mensagem por segundo (ato 3)
└── imagens/
```

### Subir o ambiente

```bash
# 1. Entrar na pasta do tutorial
cd tutoriais/filas/kafka

# 2. Criar o arquivo de variáveis a partir do exemplo
cp .env.example .env

# 3. Baixar a imagem antes da aula (plano B: não depender da rede da sala)
docker compose pull

# 4. Dar permissão de execução aos scripts (Linux/macOS)
chmod +x demo/*.sh

# 5. Subir tudo em segundo plano
docker compose up -d
```

### Verificar

```bash
docker compose ps
```

Saída esperada (após ~30 a 60 segundos):

```
NAME      IMAGE               ...   STATUS
kafka-1   apache/kafka:3.9.0  ...   Up About a minute (healthy)
kafka-2   apache/kafka:3.9.0  ...   Up About a minute (healthy)
kafka-3   apache/kafka:3.9.0  ...   Up About a minute (healthy)
```

Conferir o quórum Raft:

```bash
./demo/k.sh metadata-quorum describe --status
```

Saída esperada (o `LeaderId` pode ser 1, 2 ou 3):

```
ClusterId:              4L6g3nShT-eMCtK--X86sw
LeaderId:               2
LeaderEpoch:            1
...
CurrentVoters:          [{"id": 1, ...}, {"id": 2, ...}, {"id": 3, ...}]
```

### Reiniciar do zero

```bash
docker compose down -v && docker compose up -d
```

O `-v` apaga os volumes: tópicos, mensagens e offsets somem.

---

## 5. Configuração

Toda a configuração está no `docker-compose.yml`, em variáveis de ambiente. A imagem oficial transforma `KAFKA_ALGUMA_COISA` na propriedade `alguma.coisa` do `server.properties`.

### `.env.example`

| Variável | Para que serve |
| --- | --- |
| `KAFKA_IMAGE` | Versão fixa da imagem. Nunca `latest` |
| `KAFKA_CLUSTER_ID` | ID do cluster. Os 3 brokers precisam do mesmo valor, senão não se reconhecem |
| `HOST_IP` | Endereço anunciado para clientes externos. `localhost` para uso local; o IP da máquina para colegas acessarem |
| `KAFKA_HEAP_OPTS` | Memória da JVM de cada broker. 512 MB basta para o laboratório; o padrão do Kafka é 1 GB |

### Papéis e quórum

```yaml
KAFKA_PROCESS_ROLES: broker,controller
KAFKA_CONTROLLER_QUORUM_VOTERS: 1@kafka-1:9093,2@kafka-2:9093,3@kafka-3:9093
```

Cada nó é **broker** (guarda dados) e **controller** (vota no Raft). Com 3 votantes, o cluster tolera **1** controller fora do ar: a maioria é 2. Em produção grande, os controllers costumam ficar em máquinas separadas; aqui o modo combinado economiza contêineres.

### Listeners: por que três

```yaml
KAFKA_LISTENERS: INTERNO://:19092,CONTROLLER://:9093,EXTERNO://:9092
KAFKA_ADVERTISED_LISTENERS: INTERNO://kafka-1:19092,EXTERNO://${HOST_IP}:29092
```

Esse é o ponto que mais confunde no Kafka. O cliente conecta em **qualquer** broker (bootstrap), recebe a lista de brokers e depois conecta **direto no líder de cada partição**, usando o endereço **anunciado** (*advertised*). Por isso:

- dentro do Docker, o anúncio é `kafka-1:19092` (o nome resolve pela rede `sdtr-kafka`);
- fora do Docker, o anúncio é `${HOST_IP}:29092`, a porta publicada no host.

Se o anúncio estiver errado, o cliente conecta no bootstrap e depois falha ao tentar falar com o líder (veja a seção 8).

### Replicação e durabilidade

```yaml
KAFKA_DEFAULT_REPLICATION_FACTOR: 3   # cada partição em 3 brokers
KAFKA_MIN_INSYNC_REPLICAS: 2          # acks=all exige pelo menos 2 cópias
KAFKA_OFFSETS_TOPIC_REPLICATION_FACTOR: 3
```

Com `acks=all` no produtor, o líder só confirma a escrita quando **todas as réplicas em dia (ISR)** a tiverem, e recusa se a ISR tiver menos de 2. É a escolha de **consistência**: melhor recusar a escrita do que aceitar e perder. A seção 7 mostra isso acontecendo.

### Outros ajustes

| Variável | Por quê |
| --- | --- |
| `KAFKA_AUTO_CREATE_TOPICS_ENABLE: "false"` | Um erro de digitação no nome do tópico não cria um tópico novo em silêncio |
| `KAFKA_GROUP_INITIAL_REBALANCE_DELAY_MS: 0` | O primeiro consumidor recebe partições na hora (o padrão espera 3 s) |
| `KAFKA_LOG_DIRS: /var/lib/kafka/data` | Pasta dos dados, montada em volume nomeado para sobreviver a `docker compose restart` |

---

## 6. Demonstração

O roteiro cronometrado está em [roteiro-demo.md](roteiro-demo.md). Os comandos principais, usando o atalho `demo/k.sh`:

```bash
# Criar o tópico: 3 partições, 3 réplicas
./demo/k.sh topics --create --topic pedidos --partitions 3 --replication-factor 3
# Created topic pedidos.

# Ver líder, réplicas e ISR de cada partição
./demo/k.sh topics --describe --topic pedidos
# Topic: pedidos  Partition: 0  Leader: 2  Replicas: 2,3,1  Isr: 2,3,1
# Topic: pedidos  Partition: 1  Leader: 3  Replicas: 3,1,2  Isr: 3,1,2
# Topic: pedidos  Partition: 2  Leader: 1  Replicas: 1,2,3  Isr: 1,2,3
```

**Terminal T2 e T3: dois consumidores no mesmo grupo** (as partições são divididas entre eles):

```bash
./demo/k.sh console-consumer --topic pedidos --group loja \
  --property print.key=true --property print.partition=true --property print.offset=true
```

**Terminal T1: produzir com chave** (formato `chave:valor`, Ctrl+D para sair):

```bash
./demo/k.sh console-producer --topic pedidos \
  --property parse.key=true --property key.separator=: --producer-property acks=all
> cliente-1:pizza
> cliente-2:hamburguer
> cliente-1:refrigerante
```

Observe que `cliente-1` sempre cai na **mesma partição**, e portanto no **mesmo consumidor**: é assim que o Kafka garante ordem por chave.

```bash
# Quem está com qual partição, e quanto falta ler (LAG)
./demo/k.sh consumer-groups --describe --group loja

# Um segundo grupo lê TUDO de novo, desde o início, sem atrapalhar o primeiro
./demo/k.sh console-consumer --topic pedidos --group auditoria --from-beginning

# Reler pelo offset: as 3 primeiras mensagens da partição 0
./demo/k.sh console-consumer --topic pedidos --partition 0 --offset 0 --max-messages 3
```

### Participação da turma

Coloque o IP do seu notebook em `HOST_IP` no `.env` **antes** do `docker compose up -d` (os brokers anunciam esse endereço). No notebook do colega, com Docker:

```bash
docker run --rm -it apache/kafka:3.9.0 /opt/kafka/bin/kafka-console-producer.sh \
  --bootstrap-server <IP-DO-APRESENTADOR>:29092 --topic pedidos \
  --property parse.key=true --property key.separator=:
> colega-joao:oi do notebook do João
```

A mensagem aparece nos consumidores do apresentador.

---

## 7. Verificação e teste de falhas

### Verificar a replicação

```bash
./demo/k.sh topics --describe --topic pedidos
```

Todas as partições devem ter `Isr` com os 3 brokers.

### Teste de falha 1: um consumidor cai

Com T2 e T3 consumindo no grupo `loja`, pare o T3 com **Ctrl+C**. Em seguida:

```bash
./demo/k.sh consumer-groups --describe --group loja
```

Resultado esperado: o consumidor restante assume **todas** as partições (rebalanceamento). Mande mensagens com T1: elas chegam no T2. Feche também o T2, mande mais 5 mensagens e abra o T2 de novo: ele recebe as 5 que estavam pendentes. Isso é **desacoplamento no tempo**: o produtor não precisou saber que ninguém estava ouvindo.

### Teste de falha 2: um broker cai (o cluster continua)

Em T1, deixe o produtor contínuo rodando:

```bash
./demo/produtor-continuo.sh
```

Em outro terminal:

```bash
docker compose stop kafka-2
./demo/k.sh topics --describe --topic pedidos
```

Resultado esperado:

- a partição que tinha `Leader: 2` ganha **outro líder** (1 ou 3);
- o broker 2 some da `Isr` de todas as partições (`Isr: 3,1`);
- o produtor contínuo **não para**: a ISR ainda tem 2 réplicas, o mínimo configurado.

```bash
./demo/k.sh metadata-quorum describe --status
```

O quórum Raft continua com líder: 2 de 3 controllers estão no ar.

### Teste de falha 3: dois brokers caem (o Kafka recusa a escrita)

```bash
docker compose stop kafka-3
```

Resultado esperado: o produtor contínuo começa a mostrar erros (`NotEnoughReplicasException` ou `TimeoutException`, em até ~10 s). Só sobrou 1 cópia, abaixo do `min.insync.replicas=2`, e o quórum Raft perdeu a maioria. O Kafka **prefere não aceitar** a escrita a aceitar algo que poderia ser perdido: é o lado **C** (consistência) do teorema CAP.

### Recuperação

```bash
docker compose start kafka-2 kafka-3
# aguarde ~30 s
docker compose ps                                  # 3 healthy
./demo/k.sh topics --describe --topic pedidos      # Isr volta a ter 3 brokers
```

Os brokers que voltaram copiam o que perderam do líder e entram de novo na ISR. Os líderes podem ficar concentrados; o Kafka os redistribui sozinho depois de alguns minutos (*preferred leader election*).

---

## 8. Problemas comuns

| Sintoma | Causa | Correção |
| --- | --- | --- |
| Contêiner reinicia em loop; log com `Exited with code 137` | Falta de memória (OOM) | Feche programas, ou reduza `KAFKA_HEAP_OPTS` para `-Xmx384M -Xms384M` no `.env` |
| Cliente externo conecta e depois dá `Connection to node 2 (localhost/127.0.0.1:29093) could not be established` | `HOST_IP` errado para quem está acessando | Use o IP da máquina em `HOST_IP` e recrie: `docker compose up -d --force-recreate` |
| `Invalid cluster.id` ao subir | O volume tem dados de um cluster com outro ID | `docker compose down -v` e suba de novo |
| `UNKNOWN_TOPIC_OR_PARTITION` | O tópico não existe (criação automática está desligada de propósito) | Crie com `./demo/k.sh topics --create ...` |
| `Bind for 0.0.0.0:29092 failed: port is already allocated` | Outro serviço usando a porta | Pare o outro serviço ou troque a porta da esquerda em `ports:` |
| `./demo/k.sh: Permission denied` | Script sem permissão de execução | `chmod +x demo/*.sh` ou rode com `bash demo/k.sh ...` |
| `the input device is not a TTY` (Windows) | Git Bash sem terminal interativo | Use `winpty bash demo/k.sh ...` ou rode no WSL |
| Consumidor não recebe nada | Grupo já leu tudo (offset no fim) | Use outro `--group` ou `--from-beginning` com um grupo novo |

> **PREENCHER:** registre aqui os erros reais que vocês encontraram ao testar (princípio "Honesto" das diretrizes).

---

## 9. Limpeza

```bash
# Para e remove contêineres, rede e volumes (apaga todos os dados)
docker compose down -v --remove-orphans

# Opcional: remove a imagem baixada (~400 MB)
docker rmi apache/kafka:3.9.0

# Conferir que não sobrou nada
docker ps -a --filter name=kafka
docker volume ls --filter name=sdtr-kafka
docker network ls --filter name=sdtr-kafka
```

---

## 10. Referências

Versões consultadas: Apache Kafka 3.9.0.

- [Documentação oficial do Apache Kafka 3.9](https://kafka.apache.org/39/documentation.html)
- [KRaft: operação sem ZooKeeper](https://kafka.apache.org/39/documentation.html#kraft)
- [Imagem Docker oficial `apache/kafka`](https://hub.docker.com/r/apache/kafka) e [exemplos de Compose](https://github.com/apache/kafka/tree/trunk/docker/examples)
- [Garantias de replicação e `min.insync.replicas`](https://kafka.apache.org/39/documentation.html#replication)
- KIP-500: substituir o ZooKeeper por um quórum Raft próprio

### Para ir além (fora do escopo da demonstração)

- Separar controllers e brokers em contêineres diferentes (`process.roles=controller` / `broker`)
- Produtor idempotente e transações (*exactly-once*)
- Kafka Connect e Kafka Streams
- Painel web, como o Kafbat UI, para ver tópicos e grupos

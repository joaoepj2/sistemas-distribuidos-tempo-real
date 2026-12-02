# Apache ActiveMQ Artemis: fila durável com consumidores que caem e voltam

Tutorial da disciplina de Sistemas Distribuídos e de Tempo Real. Reserva do tema: [issue #54](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/issues/54).

| | |
| --- | --- |
| **Software** | Apache ActiveMQ Artemis 2.37.0 (imagem oficial `apache/activemq-artemis:2.37.0`) |
| **Problema distribuído** | Comunicação assíncrona com fila durável: nenhuma mensagem se perde se o consumidor ou o broker cair |
| **Nós** | 1 broker, 1 produtor e 2 ou mais consumidores (clientes em terminais diferentes e nos notebooks da turma) |
| **Tempo de demonstração** | 15 minutos ([roteiro-demo.md](roteiro-demo.md)) |
| | **Testado em** | 2026-06-XX, Windows 11, Docker Desktop 29.10.1 |
| **Autor(a)** | PREENCHER: nome ([@raco1](https://github.com/raco1)) |
| **Tutoriais irmãos** | [Apache Kafka](../kafka/README.md) e [Redpanda](../redpanda/README.md) (logs distribuídos) |

---

## 1. Visão geral

### Que problema o Artemis resolve

Um serviço de pedidos precisa mandar trabalho para um serviço de pagamento. Se chamar direto e o pagamento estiver fora do ar, o pedido falha. Com um **broker de mensagens** no meio, o pedido vai para uma **fila**, o produtor segue a vida, e o pagamento processa quando puder.

O Artemis é o broker de nova geração do projeto ActiveMQ, da Apache. Ele é uma **fila tradicional**: diferente do [Kafka](../kafka/README.md), a mensagem **sai da fila** quando um consumidor confirma (*ack*) que a processou. O que este tutorial mostra:

- **Fila durável:** mensagens persistentes vão para um *journal* em disco e sobrevivem a um travamento do broker;
- **Consumidores concorrentes:** vários consumidores na mesma fila dividem o trabalho;
- **Confirmação e reentrega:** se um consumidor cai antes de confirmar, a mensagem volta para a fila e vai para outro;
- **Dois modelos de entrega:** *anycast* (fila, cada mensagem para um consumidor) e *multicast* (tópico, cada mensagem para todos os assinantes);
- **Vários protocolos no mesmo broker:** Core, OpenWire, AMQP 1.0, MQTT e STOMP.

### Arquitetura da demonstração

```mermaid
flowchart LR
    P[Produtor<br/>artemis producer] -- "queue://pedidos" --> Q
    W[Colegas<br/>console web :8161] --> Q

    subgraph Broker [artemis - rede sdtr-artemis]
        Q[(Fila pedidos<br/>anycast, durável)]
        T((Endereço avisos<br/>multicast))
        J[(Journal<br/>volume em disco)]
        Q -. mensagens persistentes .-> J
    end

    Q -- "uma mensagem para cada" --> C1[Consumidor 1]
    Q -- "uma mensagem para cada" --> C2[Consumidor 2]
    T -- "cópia para todos" --> S1[Assinante A]
    T -- "cópia para todos" --> S2[Assinante B]
```

### Alternativas e quando não usar

| Opção | Quando faz sentido |
| --- | --- |
| **ActiveMQ Artemis** (este tutorial) | Fila de tarefas com garantia de entrega, ecossistema Java/JMS, vários protocolos em um broker só |
| RabbitMQ | Mesmo papel; usa AMQP 0-9-1 e tem roteamento por *exchanges* muito flexível |
| [Kafka](../kafka/README.md) / [Redpanda](../redpanda/README.md) | Quando é preciso guardar o histórico, reler mensagens e ter vários grupos lendo o mesmo dado |
| NATS | Mensageria leve, sem garantia forte de entrega (sem JetStream) |

**AMQP é protocolo, não software.** O Artemis implementa **AMQP 1.0** (padrão OASIS/ISO), enquanto o RabbitMQ nasceu com o **AMQP 0-9-1**, que é outro protocolo, apesar do nome. Um cliente 0-9-1 não conversa com o Artemis, e o RabbitMQ só aceita AMQP 1.0 por plugin (nativo a partir da versão 4).

**Quando não usar:** se o consumo precisa reler mensagens antigas (auditoria, reprocessamento), um log como o Kafka é melhor. Para volumes muito altos com muitos consumidores independentes, o modelo de log escala melhor.

---

## 2. Conceitos mínimos

| Termo | Significado |
| --- | --- |
| **Broker** | Servidor que recebe, guarda e entrega mensagens |
| **Endereço (address)** | Ponto de destino onde o produtor envia. Um endereço tem uma ou mais filas |
| **Fila (queue)** | Onde as mensagens ficam guardadas até alguém consumir |
| **Anycast** | Roteamento ponto a ponto: cada mensagem vai para **um** consumidor da fila |
| **Multicast** | Roteamento publicar/assinar: cada assinante recebe **uma cópia** |
| **Mensagem persistente** | Gravada no journal antes da confirmação ao produtor; sobrevive a queda do broker |
| **Ack (confirmação)** | Aviso do consumidor de que processou a mensagem; só então ela sai da fila |
| **Journal** | Arquivo de log em disco onde o Artemis grava as mensagens persistentes |

---

## 3. Pré-requisitos

| Item | Versão / valor |
| --- | --- |
| Sistema operacional | Linux (referência). macOS e Windows com Docker Desktop funcionam; no Windows, rode o script no Git Bash ou WSL |
| Docker Engine | 24 ou superior |
| Docker Compose | v2 (comando `docker compose`) |
| Memória livre | **~800 MB** (broker com 512 MB de heap + cada CLI aberta usa ~100 MB) |
| Disco | ~500 MB (imagem + journal) |

### Portas expostas

| Porta no host | Contêiner | Uso |
| --- | --- | --- |
| 61616 | artemis:61616 | Protocolo Core (CLI do Artemis, clientes JMS); aceita também OpenWire, AMQP, MQTT e STOMP |
| 5672 | artemis:5672 | AMQP 1.0 |
| 8161 | artemis:8161 | Console web (`/console`) |

---

## 4. Instalação

### Estrutura da pasta

```
tutoriais/filas/artemis/
├── README.md            # este tutorial
├── docker-compose.yml   # o broker
├── .env.example         # versão, usuário/senha de laboratório, memória
├── roteiro-demo.md      # roteiro de 15 minutos
├── demo/
│   └── a.sh             # atalho para a CLI do Artemis (já com usuário e senha)
└── imagens/
```

### Subir o ambiente

```bash
cd tutoriais/filas/artemis
cp .env.example .env
docker compose pull          # plano B: baixar em casa
chmod +x demo/*.sh
docker compose up -d
```

### Verificar

```bash
docker compose ps
```

```
NAME      IMAGE                            ...  STATUS
artemis   apache/activemq-artemis:2.37.0   ...  Up 20 seconds (healthy)
```

```bash
docker compose logs artemis | grep -E "AMQ221007|AMQ241004"
```

Saída esperada (códigos de log do Artemis):

```
... AMQ221007: Server is now active
... AMQ241004: Artemis Console available at http://0.0.0.0:8161/console
```

(Em versões anteriores à 2.31 a primeira linha dizia `Server is now live`; o código `AMQ221007` é o mesmo.)

Abra <http://localhost:8161/console> e entre com o usuário e a senha do `.env`.

### Reiniciar do zero

```bash
docker compose down -v && docker compose up -d
```

O volume guarda a instância inteira (configuração e journal). Apagá-lo faz a imagem criar um broker novo na próxima subida.

---

## 5. Configuração

### `.env.example`

| Variável | Para que serve |
| --- | --- |
| `ARTEMIS_IMAGE` | Versão fixa da imagem |
| `ARTEMIS_USER`, `ARTEMIS_PASSWORD` | Administrador criado na **primeira** subida. Mudar depois não tem efeito sem `down -v` |
| `ARTEMIS_MEMORY` | `-Xmx` do broker |

### Como a imagem cria o broker

Na primeira subida, com o volume vazio, a imagem executa:

```bash
artemis create --user $ARTEMIS_USER --password $ARTEMIS_PASSWORD --silent --require-login $EXTRA_ARGS /var/lib/artemis-instance
```

Isso gera a instância: `etc/broker.xml` (configuração), `data/` (journal) e `bin/artemis` (o comando que sobe o broker e também é o cliente de linha de comando). Nas subidas seguintes, a instância já existe e é só iniciada. Por isso o **volume nomeado** está montado na instância inteira: as mensagens persistentes ficam em `data/journal`.

| Argumento em `EXTRA_ARGS` | Por quê |
| --- | --- |
| `--http-host 0.0.0.0` | O console web escuta em todas as interfaces (senão só dentro do contêiner) |
| `--relax-jolokia` | Libera a API de gerenciamento (Jolokia) que o console usa, mesmo sem acesso por `localhost` |
| `--java-memory 512M` | Limita a JVM; o padrão de 2 GB é demais para um notebook com outros serviços |

### O que vem no `broker.xml` gerado (e importa para a demo)

Para ver: `docker compose exec artemis cat /var/lib/artemis-instance/etc/broker.xml`.

```xml
<persistence-enabled>true</persistence-enabled>   <!-- journal ligado -->
<journal-type>NIO</journal-type>                   <!-- ASYNCIO só em Linux nativo com libaio -->
<address-setting match="#">
   <dead-letter-address>DLQ</dead-letter-address>  <!-- destino após muitas falhas -->
   <max-delivery-attempts>10</max-delivery-attempts> <!-- padrão; 10 tentativas e vai para a DLQ -->
   <auto-create-queues>true</auto-create-queues>
   <auto-create-addresses>true</auto-create-addresses>
</address-setting>
```

O valor exato pode variar entre versões; confira no arquivo do seu contêiner e ajuste esta seção. Com `auto-create` ligado, enviar para `queue://pedidos` cria a fila na hora. Mesmo assim, a demo cria a fila explicitamente, para mostrar as opções.

### Anycast x multicast no nome do destino

A CLI usa prefixos no destino:

- `queue://pedidos` → endereço `pedidos` com uma fila **anycast**;
- `topic://avisos` → endereço `avisos` **multicast**; cada assinante ganha uma fila própria e temporária.

---

## 6. Demonstração

Roteiro cronometrado em [roteiro-demo.md](roteiro-demo.md). Todos os comandos usam o atalho `demo/a.sh`, que roda a CLI dentro do contêiner com o usuário e a senha do `.env`.

```bash
# Criar a fila durável, anycast
./demo/a.sh queue create --name pedidos --address pedidos --anycast --durable \
  --auto-create-address --preserve-on-no-consumers --silent

# Estado das filas (procure a linha "pedidos")
./demo/a.sh queue stat
# |NAME     |ADDRESS  |CONSUMER_COUNT|MESSAGE_COUNT|MESSAGES_ADDED|DELIVERING_COUNT|MESSAGES_ACKED|...
# |pedidos  |pedidos  |0             |0            |0             |0               |0             |...
```

**T2 e T3: dois consumidores concorrentes** (`--sleep 1000` simula 1 s de processamento por mensagem):

```bash
./demo/a.sh consumer --destination queue://pedidos --sleep 1000 --verbose
```

**T1: produzir 10 mensagens persistentes:**

```bash
./demo/a.sh producer --destination queue://pedidos --message-count 10
```

Resultado esperado: T2 e T3 recebem **5 mensagens cada**, alternadas (`test message: 0`, `2`, `4`... de um lado; `1`, `3`, `5`... do outro). Nenhuma mensagem é entregue duas vezes.

**Multicast:** com dois terminais assinando `topic://avisos`, cada um recebe **todas** as mensagens:

```bash
# T2 e T3
./demo/a.sh consumer --destination topic://avisos --verbose
# T1
./demo/a.sh producer --destination topic://avisos --message-count 3
```

Se ninguém estiver assinando, as mensagens de um tópico são descartadas: diferente da fila, não há onde guardá-las.

### Participação da turma

1. **Pelo navegador (mais fácil):** os colegas abrem `http://<IP-DO-APRESENTADOR>:8161/console`, entram com o usuário do `.env`, clicam na fila `pedidos` e usam a aba **Send Message**. As mensagens aparecem nos consumidores do apresentador.
2. **Pelo terminal, com Docker:**

```bash
docker run --rm --entrypoint /opt/activemq-artemis/bin/artemis apache/activemq-artemis:2.37.0 \
  producer --url tcp://<IP-DO-APRESENTADOR>:61616 --user artemis --password sdtr-lab-2026 \
  --destination queue://pedidos --message-count 3 --message "oi do <nome>"
```

---

## 7. Verificação e teste de falhas

### Teste de falha 1: consumidor cai no meio do processamento (reentrega)

Em T2, um consumidor **transacional** que confirma de 5 em 5 mensagens e demora 2 s em cada uma:

```bash
./demo/a.sh consumer --destination queue://pedidos --txt-size 5 --sleep 2000 --verbose
```

Em T1, envie 10 mensagens. Depois de T2 mostrar 2 ou 3 mensagens recebidas (antes da 5ª), aperte **Ctrl+C** em T2.

```bash
./demo/a.sh producer --destination queue://pedidos --message-count 10
# ... Ctrl+C no T2 ...
./demo/a.sh queue stat
```

Resultado esperado: `MESSAGE_COUNT` da fila `pedidos` volta a **10**. As mensagens recebidas pelo T2 não foram confirmadas (a transação não foi concluída), então o broker as **devolve à fila**. Abra outro consumidor: ele recebe as 10, inclusive as que o T2 já tinha visto. É a garantia **"pelo menos uma vez"** (*at-least-once*): uma mensagem pode ser entregue mais de uma vez, mas não se perde. O consumidor precisa ser **idempotente**.

### Teste de falha 2: consumidores desligados (desacoplamento no tempo)

Com **nenhum** consumidor aberto, envie 5 mensagens e confira `MESSAGE_COUNT: 5`. Abra um consumidor: ele recebe as 5. O produtor não precisou esperar.

### Teste de falha 3: o broker trava (persistente x não persistente)

```bash
# Sem consumidores: 5 persistentes e 5 não persistentes
./demo/a.sh producer --destination queue://pedidos --message-count 5
./demo/a.sh producer --destination queue://pedidos --message-count 5 --non-persistent
./demo/a.sh queue stat          # pedidos: MESSAGE_COUNT 10

# Simular travamento: SIGKILL, sem desligamento educado
docker compose kill artemis
docker compose start artemis
# aguarde ficar healthy (docker compose ps)
./demo/a.sh queue stat          # pedidos: MESSAGE_COUNT 5
```

Resultado esperado: só as **5 persistentes** sobrevivem. Elas estavam no journal em disco (volume). As não persistentes estavam só na memória. Persistência custa desempenho (escrita em disco); por isso o produtor escolhe por mensagem.

### O ponto único de falha

Enquanto o broker está fora do ar, ninguém produz nem consome: o broker é um **ponto único de falha**. A persistência garante que nada se perde, mas não garante **disponibilidade**. A solução do Artemis é um par **primário/backup** com replicação do journal (veja "Para ir além"), equivalente ao que o Kafka e o Redpanda fazem com réplicas de partição.

---

## 8. Problemas comuns

| Sintoma | Causa | Correção |
| --- | --- | --- |
| `AMQ229031: Unable to validate user` | Senha errada, ou o `.env` mudou depois da primeira subida | Use a senha original, ou `docker compose down -v` para recriar o broker |
| Console abre mas mostra "Unauthorized" ou fica em branco | Acesso por IP sem `--relax-jolokia` | Confirme `EXTRA_ARGS` no compose e recrie com `down -v` |
| `Bind for 0.0.0.0:5672 failed` | RabbitMQ rodando na máquina (mesma porta) | Pare o RabbitMQ ou troque a porta da esquerda em `ports:` |
| Um consumidor recebe tudo e o outro nada | O segundo foi aberto depois do envio; o primeiro já tinha pegado as mensagens (buffer de pré-busca) | Abra os dois consumidores **antes** de produzir |
| `the input device is not a TTY` (Windows) | Git Bash | `winpty bash demo/a.sh ...` ou WSL |
| Mensagens somem após várias falhas | Foram para a fila `DLQ` depois de `max-delivery-attempts` | `./demo/a.sh browser --destination queue://DLQ` |


---

## 9. Limpeza

```bash
docker compose down -v --remove-orphans

# Opcional: remover a imagem
docker rmi apache/activemq-artemis:2.37.0

# Conferir
docker ps -a --filter name=artemis
docker volume ls --filter name=sdtr-artemis
docker network ls --filter name=sdtr-artemis
```

---

## 10. Referências

Versão consultada: Apache ActiveMQ Artemis 2.37.0.

- [Documentação do ActiveMQ Artemis](https://activemq.apache.org/components/artemis/documentation/latest/)
- [Modelo de endereços: anycast e multicast](https://activemq.apache.org/components/artemis/documentation/latest/address-model.html)
- [Persistência e journal](https://activemq.apache.org/components/artemis/documentation/latest/persistence.html)
- [Reentrega e dead letter](https://activemq.apache.org/components/artemis/documentation/latest/undelivered-messages.html)
- [Imagem Docker oficial](https://hub.docker.com/r/apache/activemq-artemis)
- [Alta disponibilidade e failover](https://activemq.apache.org/components/artemis/documentation/latest/ha.html)

# Roteiro da demonstração: Apache Kafka (15 min + 5 de perguntas)

Tutorial completo: [README.md](README.md)

## Antes da aula (checklist)

- [ ] `docker compose pull` feito em casa (imagem de ~400 MB já no notebook)
- [ ] `cp .env.example .env` feito, com o **IP do notebook** em `HOST_IP` (para a turma participar)
- [ ] `chmod +x demo/*.sh`
- [ ] Ensaio completo com `docker compose down -v && docker compose up -d`
- [ ] Ambiente **já iniciado** em outra janela (plano B do ato 1); o Kafka leva ~1 min para ficar `healthy`
- [ ] Tópico `pedidos` **ainda não criado** (criar faz parte do ato 2)
- [ ] Gravação da demonstração inteira (OBS ou `asciinema rec`) para o pior caso
- [ ] IP escrito no quadro para os colegas
- [ ] Quatro terminais na pasta `tutoriais/filas/kafka`: **T1** (comandos), **T2** e **T3** (consumidores do grupo `loja`), **T4** (produtor contínuo)
- [ ] Fonte do terminal grande

---

## Ato 1: Subir (3 min), de 0:00 a 3:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 0:00 | "Kafka é um log distribuído: quem escreve não espera quem lê." Mostrar o diagrama do README | | |
| 0:45 | Subir | T1: `docker compose up -d` | 3 contêineres `Started` |
| 1:30 | Saúde | T1: `docker compose ps` | 3 `(healthy)` (pode levar ~1 min) |
| 2:15 | "Não tem ZooKeeper: os próprios brokers elegem um líder por Raft" | T1: `./demo/k.sh metadata-quorum describe --status` | `LeaderId: N`, 3 em `CurrentVoters` |

**Plano B:** se o `up` passar de 1 minuto, mude para a janela com o ambiente pré-iniciado.

---

## Ato 2: Funcionar (7 min), de 3:00 a 10:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 3:00 | Criar tópico com 3 partições e 3 réplicas | T1: `./demo/k.sh topics --create --topic pedidos --partitions 3 --replication-factor 3` | `Created topic pedidos.` |
| 3:30 | "Cada partição tem um líder diferente e cópias nos outros brokers" | T1: `./demo/k.sh topics --describe --topic pedidos` | 3 linhas, `Isr` com 3 brokers |
| 4:15 | Dois consumidores no mesmo grupo | T2 e T3: `./demo/k.sh console-consumer --topic pedidos --group loja --property print.key=true --property print.partition=true` | (esperando) |
| 5:00 | Produzir com chave | T1: `./demo/k.sh console-producer --topic pedidos --property parse.key=true --property key.separator=:` e digitar `cliente-1:pizza`, `cliente-2:suco`, `cliente-1:sorvete` | Mensagens divididas entre T2 e T3; `cliente-1` sempre no mesmo |
| 6:00 | "Mesma chave, mesma partição: ordem garantida por cliente" | (apontar o número da partição nos consumidores) | |
| 6:30 | **Turma participa:** colegas produzem do próprio notebook | Colega: `docker run --rm -it apache/kafka:3.9.0 /opt/kafka/bin/kafka-console-producer.sh --bootstrap-server <IP>:29092 --topic pedidos --property parse.key=true --property key.separator=:` e digita `<nome>:oi` | Mensagens aparecem em T2/T3 |
| 8:30 | "A mensagem não some quando é lida": outro grupo lê tudo do começo | T1 (Ctrl+D no produtor antes): `./demo/k.sh console-consumer --topic pedidos --group auditoria --from-beginning` | Todas as mensagens de novo |
| 9:30 | Reler por offset | T1: `./demo/k.sh console-consumer --topic pedidos --partition 0 --offset 0 --max-messages 3` | 3 mensagens da partição 0 |

**Plano B da participação:** se a rede da sala não deixar os colegas conectarem, peça que ditem nomes e você digita no T1.

---

## Ato 3: Falhar (5 min), de 10:00 a 15:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 10:00 | Derrubar um consumidor | T3: Ctrl+C. T1: `./demo/k.sh consumer-groups --describe --group loja` | Todas as partições com o consumidor do T2 |
| 10:45 | Produtor contínuo | T4: `./demo/produtor-continuo.sh` | Uma mensagem por segundo chegando em T2 |
| 11:15 | **Derrubar um broker** | T1: `docker compose stop kafka-2` | T4 e T2 seguem funcionando |
| 11:45 | "Outro broker virou líder; a cópia 2 saiu da ISR" | T1: `./demo/k.sh topics --describe --topic pedidos` | Nenhum `Leader: 2`; `Isr` com 2 brokers |
| 12:30 | **Derrubar o segundo broker** | T1: `docker compose stop kafka-3` | Em até ~10 s, T4 mostra `NotEnoughReplicas` ou `TimeoutException` |
| 13:15 | "O Kafka recusa a escrita em vez de arriscar perder: consistência acima de disponibilidade" | | |
| 13:45 | Recuperar | T1: `docker compose start kafka-2 kafka-3` e, após ~30 s, `./demo/k.sh topics --describe --topic pedidos` | `Isr` volta a ter 3 brokers; T4 volta a enviar |
| 14:30 | **Fechamento** | | Frase abaixo |

**Frase de fechamento:** "O Kafka desacopla produtor e consumidor no tempo, replica cada partição em vários brokers e, quando perde réplicas demais, escolhe consistência em vez de disponibilidade."

**Plano B do ato 3:** se algo travar, mostre o vídeo gravado a partir do minuto 10.

---

## Perguntas prováveis

- **Qual a diferença para o RabbitMQ?** No RabbitMQ a mensagem sai da fila quando é confirmada; no Kafka ela fica no log e cada grupo guarda seu offset.
- **Por que 3 brokers e não 2?** O Raft precisa de maioria. Com 2, perder 1 já para tudo; com 3, aguenta 1 falha.
- **E o Redpanda?** Mesma API, outra implementação (C++, sem JVM). Veja o [tutorial do Redpanda](../redpanda/README.md).

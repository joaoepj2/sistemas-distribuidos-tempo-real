# Roteiro da demonstração: ActiveMQ Artemis (15 min + 5 de perguntas)

Tutorial completo: [README.md](README.md)

## Antes da aula (checklist)

- [ ] `docker compose pull` feito em casa
- [ ] `cp .env.example .env` feito
- [ ] `chmod +x demo/*.sh`
- [ ] Ensaio completo com `docker compose down -v && docker compose up -d`
- [ ] Ambiente **já iniciado** em outra janela (plano B do ato 1)
- [ ] Navegador logado em <http://localhost:8161/console>
- [ ] Gravação da demonstração (OBS ou `asciinema rec`)
- [ ] IP do notebook e usuário/senha do `.env` escritos no quadro
- [ ] Três terminais na pasta `tutoriais/filas/activemq-artemis`: **T1** (comandos), **T2** e **T3** (consumidores)

---

## Ato 1: Subir (3 min), de 0:00 a 3:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 0:00 | "Uma fila guarda o trabalho até alguém processar. Hoje: o que acontece quando o consumidor ou o broker cai?" Diagrama do README | | |
| 0:45 | Subir | T1: `docker compose up -d` | `artemis Started` |
| 1:30 | Saúde | T1: `docker compose ps` | `(healthy)` |
| 2:00 | Broker ativo | T1: `docker compose logs artemis \| grep AMQ221007` | `Server is now active` |
| 2:30 | Console web | Navegador em `:8161/console` | Painel com o broker |

**Plano B:** janela com o ambiente pré-iniciado.

---

## Ato 2: Funcionar (7 min), de 3:00 a 10:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 3:00 | Criar fila durável anycast | T1: `./demo/a.sh queue create --name pedidos --address pedidos --anycast --durable --auto-create-address --preserve-on-no-consumers --silent` | Fila criada |
| 3:30 | Dois consumidores concorrentes | T2 e T3: `./demo/a.sh consumer --destination queue://pedidos --sleep 1000 --verbose` | (esperando) |
| 4:00 | Produzir 10 | T1: `./demo/a.sh producer --destination queue://pedidos --message-count 10` | T2 e T3 recebem 5 cada, alternadas |
| 5:00 | "Cada mensagem foi para UM consumidor: divisão de trabalho" | | |
| 5:30 | **Turma participa** pelo console | Colegas: `http://<IP>:8161/console` → fila `pedidos` → Send Message, com o próprio nome no corpo | Mensagens aparecem em T2/T3 |
| 7:30 | Multicast: Ctrl+C em T2 e T3, e assinar o tópico | T2 e T3: `./demo/a.sh consumer --destination topic://avisos --verbose` | (esperando) |
| 8:15 | Publicar 3 avisos | T1: `./demo/a.sh producer --destination topic://avisos --message-count 3` | T2 **e** T3 recebem os 3 |
| 9:00 | "Fila: um recebe. Tópico: todos recebem." Ctrl+C em T2 e T3 | | |

**Plano B da participação:** colegas ditam nomes; você usa `--message "nome"` no producer.

---

## Ato 3: Falhar (5 min), de 10:00 a 15:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 10:00 | Consumidor transacional lento | T2: `./demo/a.sh consumer --destination queue://pedidos --txt-size 5 --sleep 2000 --verbose` | (esperando) |
| 10:15 | Enviar 10 | T1: `./demo/a.sh producer --destination queue://pedidos --message-count 10` | T2 começa a receber |
| 10:30 | **Derrubar o consumidor** antes da 5ª mensagem | T2: Ctrl+C | |
| 10:45 | "Ele viu as mensagens, mas não confirmou" | T1: `./demo/a.sh queue stat` | `pedidos` com `MESSAGE_COUNT 10` |
| 11:15 | Outro consumidor pega tudo | T3: `./demo/a.sh consumer --destination queue://pedidos --message-count 10 --verbose` | 10 mensagens, inclusive as já vistas |
| 12:00 | "Entrega pelo menos uma vez: não perde, mas pode repetir" | | |
| 12:30 | Persistente x não persistente | T1: `./demo/a.sh producer --destination queue://pedidos --message-count 5` e `./demo/a.sh producer --destination queue://pedidos --message-count 5 --non-persistent`; `./demo/a.sh queue stat` | `MESSAGE_COUNT 10` |
| 13:15 | **Travar o broker** | T1: `docker compose kill artemis && docker compose start artemis` | |
| 13:45 | Conferir | T1: `docker compose ps` (até `healthy`) e `./demo/a.sh queue stat` | `MESSAGE_COUNT 5` |
| 14:15 | "As persistentes estavam no journal em disco" | | |
| 14:30 | **Fechamento** | | Frase abaixo |

**Frase de fechamento:** "A fila desacopla produtor e consumidor no tempo e, com persistência e confirmação, garante entrega pelo menos uma vez; mas um broker só ainda é ponto único de falha, e a resposta para isso é replicação."

**Plano B do ato 3:** vídeo gravado a partir do minuto 10.

---
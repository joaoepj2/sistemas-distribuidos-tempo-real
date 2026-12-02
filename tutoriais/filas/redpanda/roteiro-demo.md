# Roteiro da demonstração: Redpanda (15 min + 5 de perguntas)

Tutorial completo: [README.md](README.md)

## Antes da aula (checklist)

- [ ] `docker compose pull` feito em casa (imagens já no notebook)
- [ ] `cp .env.example .env` com o **IP do notebook** em `HOST_IP`
- [ ] `chmod +x demo/*.sh`
- [ ] Ensaio completo com `docker compose down -v && docker compose up -d`
- [ ] Ambiente **já iniciado** em outra janela (plano B do ato 1)
- [ ] Tópico `pedidos` ainda **não** criado
- [ ] Navegador aberto em <http://localhost:8080>
- [ ] Gravação da demonstração (OBS ou `asciinema rec`)
- [ ] IP no quadro para os colegas
- [ ] Quatro terminais na pasta `tutoriais/filas/redpanda`, todos com `alias rpk='docker compose exec redpanda-0 rpk'`: **T1** (comandos), **T2** e **T3** (consumidores), **T4** (produtor contínuo)

---

## Ato 1: Subir (3 min), de 0:00 a 3:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 0:00 | "Redpanda fala a língua do Kafka, mas é um binário só, sem JVM." Diagrama do README | | |
| 0:45 | Subir e **cronometrar** | T1: `time docker compose up -d` | 4 contêineres `Started` |
| 1:30 | Saúde | T1: `docker compose ps` | 3 nós `(healthy)` + console |
| 2:15 | "Quem é o controller?" | T1: `rpk cluster health` | `Healthy: true`, `All nodes: [0 1 2]` |

**Plano B:** usar a janela com o ambiente pré-iniciado.

---

## Ato 2: Funcionar (7 min), de 3:00 a 10:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 3:00 | Criar o tópico | T1: `rpk topic create pedidos -p 3 -r 3` | `pedidos  OK` |
| 3:30 | "Cada partição é um grupo Raft com líder próprio" | T1: `rpk topic describe pedidos -p` | 3 partições, líderes diferentes |
| 4:15 | Dois consumidores no grupo `loja` | T2 e T3: `rpk topic consume pedidos -g loja -f 'partição %p - %k: %v\n'` | (esperando) |
| 5:00 | Produzir com chave | T1: `rpk topic produce pedidos -f '%k %v\n'` e digitar `cliente-1 pizza`, `cliente-2 suco`, `cliente-1 sorvete` | Divididas entre T2 e T3; `cliente-1` sempre no mesmo |
| 6:00 | **Turma participa pelo navegador** | Colegas: `http://<IP>:8080` → Topics → pedidos → Produce Record, chave = nome | Mensagens aparecem em T2/T3 |
| 8:00 | Mostrar as mensagens no Console | Navegador: aba Messages do tópico | Lista com partição e offset |
| 8:45 | "Ler não apaga": outro grupo lê do começo | T1 (Ctrl+C no produtor): `rpk topic consume pedidos -g auditoria -o start -n 10` | 10 primeiras mensagens |
| 9:30 | Lag do grupo | T1: `rpk group describe loja` | Membros, partições, `LAG 0` |

**Plano B da participação:** os colegas ditam nomes e você digita no T1.

---

## Ato 3: Falhar (5 min), de 10:00 a 15:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 10:00 | Derrubar um consumidor | T3: Ctrl+C. T1: `rpk group describe loja` | T2 com as 3 partições |
| 10:30 | Produtor contínuo | T4: `./demo/produtor-continuo.sh` | 1 mensagem/s chegando em T2 |
| 11:00 | **Derrubar um nó** | T1: `docker compose stop redpanda-2` | T4 e T2 continuam |
| 11:30 | "Raft: 2 de 3 é maioria, partições elegem novo líder" | T1: `rpk cluster health` e `rpk topic describe pedidos -p` | `Nodes down: [2]`; nenhum líder no nó 2 |
| 12:30 | **Derrubar o segundo nó** | T1: `docker compose stop redpanda-1` | Em ~10 s, T4 mostra timeouts |
| 13:15 | "Sem maioria não há líder: a escrita para para não divergir" | | |
| 13:45 | Recuperar | T1: `docker compose start redpanda-1 redpanda-2`; depois `rpk cluster health` | `Healthy: true`; T4 volta |
| 14:30 | **Fechamento** | | Frase abaixo |

**Frase de fechamento:** "O Redpanda entrega o mesmo desacoplamento do Kafka, mas replica cada partição com Raft: enquanto houver maioria, ele elege líder e segue; sem maioria, escolhe consistência."

**Plano B do ato 3:** vídeo gravado a partir do minuto 10.

---

## Perguntas prováveis

- **Se é compatível com Kafka, por que existe?** Menos peças (sem JVM, sem quórum separado), latência mais previsível e instalação mais simples.
- **Posso trocar o Kafka pelo Redpanda sem mudar o código?** Na maioria dos casos, sim: os clientes falam o mesmo protocolo. Na participação pelo terminal usamos até a ferramenta do próprio Kafka.
- **E a licença?** BSL no núcleo, diferente da Apache 2.0 do Kafka.

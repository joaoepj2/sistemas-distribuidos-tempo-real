# Tutorial: RabbitMQ — Filas e Comunicação Assíncrona

**Disciplina:** Sistemas Distribuídos e de Tempo Real  
**Autor:** José Cleber · **Issue:** [#32](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/issues/32)  
**Data dos testes do autor:** 29/11/2026 · **Ambiente:** Windows, PowerShell 5.1, Docker Desktop com Linux/WSL2  
**Status:** os testes relatados foram executados no computador do autor. Os arquivos desta entrega foram revisados estaticamente; **a execução deste ZIP em uma máquina limpa e a revisão cruzada por outro aluno continuam pendentes**.

> **Em 3 comandos, após instalar Docker:** copie `.env.example` para `.env`, execute `docker compose up -d` e verifique `docker compose ps`. Os produtores e consumidores são iniciados sob demanda pelos comandos abaixo, sem instalar Python localmente.

## 1. Visão geral

O RabbitMQ é um middleware (broker de mensagens) que permite comunicação **assíncrona**: produtores publicam mensagens, enquanto consumidores as processam quando estiverem disponíveis. Ele reduz o acoplamento temporal entre serviços. É útil para tarefas em segundo plano, processamento de pedidos, notificações e integração de sistemas. Para comunicação síncrona, uma API HTTP/gRPC pode ser mais adequada; para retenção prolongada e reprocessamento de grandes fluxos, Kafka pode ser uma alternativa. RabbitMQ é a **implementação** escolhida; AMQP é o protocolo de mensageria utilizado, não um produto concorrente.

```text
[Produtor Python] -- AMQP --> [RabbitMQ: exchange -> fila durável]
                                             |             |
                                             v             v
                                       [Consumidor 1] [Consumidor 2]
```

Todos os serviços executam em contêineres de uma rede Docker dedicada. São dois consumidores independentes conectados à mesma fila, suficientes para demonstrar comportamento distribuído **entre processos**; este laboratório **não** é um cluster de brokers de alta disponibilidade. A queda do broker não é tolerada por outro broker neste cenário.

## 2. Conceitos mínimos

| Termo | Significado |
|---|---|
| Broker | Servidor que recebe, roteia e entrega mensagens. |
| Produtor | Aplicação que publica mensagens. |
| Consumidor | Aplicação que recebe e processa mensagens. |
| Fila | Estrutura que armazena mensagens aguardando entrega/confirmação. |
| Exchange | Componente que roteia mensagens para filas por bindings. |
| Binding | Associação entre exchange, fila e chave/padrão de roteamento. |
| ACK | Confirmação manual de que um consumidor processou uma entrega. |
| Routing key | Chave de roteamento usada pela exchange `direct` ou `topic`. |

A exchange `direct` usa correspondência exata; a `topic` aceita padrões (`*` = uma palavra, `#` = zero ou mais palavras). Mensagens persistentes em fila durável ajudam a resistir a reinicializações do broker, mas não substituem backups ou um cluster redundante. A reentrega proporciona processamento **pelo menos uma vez**, não exatamente uma vez.

## 3. Pré-requisitos

- Windows 10/11 com Docker Desktop em modo Linux/WSL2, **ou** Linux com Docker Engine e plugin Compose.
- Docker e Compose disponíveis: `docker --version`, `docker compose version`, `docker info`.
- Docker Compose **>= 2.20**, conforme orientação da disciplina. Testado com Docker Engine 29.9.2 e Compose 5.6.1.
- Conexão à internet para baixar inicialmente as imagens `rabbitmq:4.4.1-management` e `python:3.12.16-slim`, além de `pika==1.3.2` durante o build. Depois do download/build, o laboratório pode funcionar sem conexão externa.
- Memória: reservar aproximadamente **2 GiB livres para o laboratório** como recomendação inicial de planejamento, **não** como medição de consumo total. No teste, o painel do broker indicou ~148 MiB; o consumo varia. Conferir por `docker stats`.
- Espaço livre: recomendação de pelo menos **2 GiB** para imagens e volumes, não medição exata. Conferir `docker system df`.

| Publicada no host | Dentro do contêiner | Uso |
|---|---|---|
| `127.0.0.1:5673` (ajustável) | `5672/tcp` | AMQP para clientes locais |
| `127.0.0.1:15673` (ajustável) | `15672/tcp` | Interface web RabbitMQ |

Apenas o host local acessa essas portas por padrão. Não use estas credenciais de demonstração em servidor público.

## 4. Instalação

Baixe este diretório completo (não somente o README). Abra PowerShell ou terminal Linux **dentro desta pasta**, onde está `docker-compose.yml`.

**Windows PowerShell 5.1:**

```powershell
Copy-Item .env.example .env
docker compose config --quiet
docker compose up -d
docker compose ps
docker compose exec rabbitmq rabbitmq-diagnostics -q ping
```

**Linux/macOS:**

```bash
cp .env.example .env
docker compose config --quiet
docker compose up -d
docker compose ps
docker compose exec rabbitmq rabbitmq-diagnostics -q ping
```

Se aparecer `health: starting`, aguarde até `healthy`; `Ping succeeded` confirma a resposta do nó. Abra `http://localhost:15673`, login `laboratorio`, senha `rabbitmq123` (credenciais de exemplo definidas em `.env`). O `docker compose up -d` inicia o **broker**. Os produtores e consumidores são executados sob demanda com `docker compose run --rm`, conforme a demonstração.

Para construir as imagens Python pela primeira vez, ainda dentro da pasta do tutorial:

```bash
docker compose build produtor consumidor
```

**Por que este comando adicional?** O `docker compose up -d` inicia o servidor RabbitMQ com um único comando, enquanto as duas aplicações são serviços sob demanda (`profiles: ["manual"]`). A construção explícita deixa as imagens dos programas prontas para os testes sem iniciar consumidores que esvaziariam a fila antes da demonstração.

Não precisa instalar Python no computador. Se você alterar um arquivo `.py`, reconstrua as imagens antes de repetir o teste.

## 5. Configuração

Arquivos:

```text
rabbitmq/
├── README.md              # este tutorial
├── roteiro-demo.md        # roteiro de 15 minutos e plano B
├── docker-compose.yml     # broker + apps sob demanda, rede e volume
├── .env.example           # valores públicos de exemplo
├── .gitignore             # impede o envio de .env
├── .dockerignore          # impede que .env entre no contexto de build
├── Dockerfile.app         # imagem Python com Pika
├── produtor.py            # cinco mensagens persistentes
├── consumidor.py          # ACK e modo de falha
├── roteamento.py          # exchanges direct e topic
├── REVISAO-CRUZADA.md     # ficha de testes de outro aluno (pendente)
└── imagens/               # capturas reais do autor
```

- `.env`: copie de `.env.example`; escolha suas próprias credenciais locais. **Não versione `.env`.** A senha publicada no exemplo é apenas de laboratório.
- `.dockerignore`: impede o envio de `.env` e arquivos temporários para o contexto de construção Python.
- `AMQP_PORT` e `WEB_PORT`: altere no `.env` se as portas já estiverem em uso (exemplo: `5674` e `15674`). Nesse caso, use a porta web nova no navegador.
- `rabbitmq:4.4.1-management`: imagem do broker com plugin Management.
- `python:3.12.16-slim` e `pika==1.3.2`: versões escolhidas no laboratório do autor.
- Rede `rede_rabbitmq`: DNS interno do Docker permite que os programas acessem o broker pelo nome `rabbitmq`.
- Volume `rabbitmq_dados`: mantém dados do broker entre reinicializações comuns. **Não é backup.**
- `profiles: ["manual"]`: produtor e consumidor não ficam rodando continuamente após `up -d`; isso permite montar demonstrações controladas.
- `depends_on: condition: service_healthy`: executa aplicativos apenas quando o healthcheck do RabbitMQ reporta saúde.

## 6. Demonstração

### A. Mensageria básica

Com o broker saudável, execute:

```bash
docker compose run --rm produtor
```

Saída esperada: `[PRODUTOR] Enviada: Tarefa numero 1` até `5`. No painel **Queues and Streams**, a fila `tarefas` deverá exibir `Ready: 5`, `Unacked: 0`, se nenhum consumidor estiver conectado. Depois:

```bash
docker compose run --rm consumidor
```

Saída esperada: cinco linhas `[CONSUMIDOR] Recebida: ...` e cinco `[CONSUMIDOR] ACK enviado.`. Pressione `Ctrl+C` quando terminar. A fila deverá mostrar `Ready: 0`, `Unacked: 0`, `Total: 0`.

### B. Consumidores concorrentes

Em **duas janelas de terminal**, na pasta do tutorial, execute em cada uma:

```bash
docker compose run --rm consumidor
```

Em **terceira janela**, execute `docker compose run --rm produtor`. As cinco tarefas se distribuem pelos consumidores em proporção variável. No teste do autor: o primeiro recebeu 1, 3 e 5; o segundo, 2 e 4. Não há garantia da mesma divisão em outras máquinas. Pare ambos os consumidores com `Ctrl+C` após concluir.

### C. Exchanges Direct e Topic

```bash
docker compose run --rm produtor python -u roteamento.py direct
docker compose run --rm produtor python -u roteamento.py topic
```

| Exchange | Fila | Mensagens esperadas |
|---|---|---:|
| `lab.direct` | `lab.direct.erros` | 2 |
| `lab.direct` | `lab.direct.informacoes` | 1 |
| `lab.topic` | `lab.topic.pedidos` | 2 |
| `lab.topic` | `lab.topic.pagamentos` | 2 |

Em `direct`, as chaves são `erro` e `info`; em `topic`, os padrões são `pedido.*` e `pagamento.#`. O script **apaga as mensagens existentes somente nas filas do roteamento em questão** antes de publicar, para repetir contagens com segurança em ambiente didático. **Não execute o script com mensagens reais nessas filas.**

### D. Simulação de falha e reentrega

Pare consumidores existentes e verifique que a fila `tarefas` esteja vazia. Publique cinco mensagens:

```bash
docker compose run --rm produtor
```

Em outro terminal, inicie o consumidor que não confirma:

```bash
docker compose run --rm --name rabbitmq-tutorial-falha -e SIMULAR_FALHA=1 consumidor
```

Saída esperada: `[FALHA] Mensagem recebida, mas sem ACK.`. Acompanhe o painel: `Ready: 4`, `Unacked: 1`, `Total: 5`. **Em um terceiro terminal, interrompa o contêiner enquanto ele aguarda:**

```bash
docker kill rabbitmq-tutorial-falha
```

Depois que a conexão cair, a fila deve voltar a `Ready: 5`, `Unacked: 0`. Em seguida:

```bash
docker compose run --rm consumidor
```

Saída esperada: todas as cinco tarefas recebidas e confirmadas, incluindo a primeira reentregue. Depois `Ctrl+C`. Nota: o consumidor de demonstração usa uma pausa bloqueante de até 120 s; por causa do heartbeat da conexão, **execute a interrupção logo após observar o aviso de falha**, preferencialmente nos primeiros 20 segundos. No uso real, sistemas devem tratar tempos de processamento e heartbeats adequadamente.

## 7. Verificação e teste de falhas

Comandos úteis:

```bash
docker compose ps
docker compose exec rabbitmq rabbitmq-diagnostics -q ping
docker compose logs --tail=50 rabbitmq
docker stats --no-stream
```

Critérios de aprovação: broker `healthy`, `Ping succeeded`, cinco mensagens recebidas com ACK, distribuição entre dois consumidores, contagens das quatro filas de roteamento e reentrega de mensagem não confirmada após queda do consumidor. O mecanismo ilustrado é **at-least-once**: consumidores reais devem ser idempotentes para lidar com duplicações.

**Limitação:** este tutorial demonstra a falha do **consumidor**, não failover do próprio broker. Para disponibilidade diante de falha do broker seriam necessários brokers redundantes, outra arquitetura e testes específicos.

## 8. Problemas comuns

| Sintoma | Possível causa | Correção |
|---|---|---|
| `docker` não é reconhecido | Docker ausente no PATH | Instale/abra o Docker Desktop ou Docker Engine. |
| `Cannot connect to Docker daemon` | Docker Engine parado | Abra Docker Desktop ou inicie Docker no Linux. |
| Porta já utilizada | Outra aplicação ocupa `5673` ou `15673` | Altere `AMQP_PORT`/`WEB_PORT` em `.env`, por exemplo `5674`/`15674`. |
| `no such service: consumidor` | Terminal na pasta errada ou Compose antigo | Entre na pasta que contém **este** `docker-compose.yml`; rode `docker compose config --services`. |
| Broker `health: starting` | Inicialização ainda em curso | Consulte `docker compose ps` e `docker compose logs rabbitmq`. |
| Erro de login | `.env` diferente das credenciais persistidas no volume | Use credenciais originais ou reinicie **apenas o laboratório** com `docker compose down -v` (apaga seus dados). |
| Build falha ao instalar Pika | Falta de rede durante download | Conecte à internet para primeiro build; mantenha imagens previamente baixadas para aula. |
| Não aparece mensagem na fila | Consumidor já processou | Pare consumidores, repita o produtor e confira novamente. |
| Mensagem duplicada após falha | ACK não chegou ao broker | É esperado em `at-least-once`; implemente idempotência no mundo real. |

**Erros reais encontrados pelo autor:** comando `docker compose run --rm consumidor` foi executado na pasta do laboratório antigo e exibiu `no such service: consumidor`; resolvido entrando na pasta do Compose unificado. Uma sugestão automática do Docker AI/Gordon apareceu após encerramento proposital do contêiner — não representou falha do broker.

## 9. Limpeza

**Antes:** pare consumidores com `Ctrl+C`. Para interromper e remover contêineres e a rede **sem apagar o volume de mensagens**:

```bash
docker compose down
```

Para **reiniciar este laboratório do zero**, apagando também os dados RabbitMQ deste projeto:

```bash
docker compose down -v
```

**Atenção:** `-v` apaga as filas, mensagens e usuários persistidos neste volume; não execute se quiser preservar evidências. Esses comandos atuam no projeto Compose atual, não em projetos como o BioIoT. As imagens Docker podem permanecer em cache para uma nova execução.

### Evidências reais do computador do autor

As imagens abaixo são capturas de tela fornecidas durante os testes em 29/11/2026; não são saídas produzidas por uma execução automatizada deste ZIP.

| Evidência | O que mostra |
|---|---|
| ![Broker acessível](imagens/01-painel-broker.png) | Painel de administração RabbitMQ do primeiro ambiente validado. |
| ![Mensagens na fila](imagens/02-fila-cinco-mensagens.png) | Fila `tarefas` com cinco mensagens prontas, antes do consumo. |
| ![Dois roteamentos](imagens/03-filtragem-direct-topic.png) | Cinco filas após testes Direct e Topic na versão final. |
| ![Sem ACK antes da falha](imagens/04-falha-sem-ack.png) | `tarefas` com `Ready=4` e `Unacked=1`. |
| ![Recuperação concluída](imagens/05-recuperacao-concluida.png) | Fila `tarefas` vazia depois do novo consumidor confirmar as cinco mensagens. |

O teste de **dois consumidores** foi comprovado pelos logs fornecidos (3 tarefas em um processo e 2 no outro). A divisão é não determinística. A ausência de um print específico desses dois terminais não altera os resultados registrados, mas capturá-lo durante a revisão cruzada aumenta a qualidade das evidências.

## 10. Referências

- [Documentação oficial do RabbitMQ](https://www.rabbitmq.com/docs) — conceitos, filas e broker (acesso em 29/11/2026).
- [RabbitMQ: Work Queues (tutorial Python)](https://www.rabbitmq.com/tutorials/tutorial-two-python) — ACK, consumidores e filas duráveis.
- [RabbitMQ: Routing (Direct)](https://www.rabbitmq.com/tutorials/tutorial-four-python) — exchanges direct.
- [RabbitMQ: Topics](https://www.rabbitmq.com/tutorials/tutorial-five-python) — padrões de roteamento.
- [Docker Compose — documentação oficial](https://docs.docker.com/compose/) — serviços, profiles, volumes e comandos.
- [Pika — documentação](https://pika.readthedocs.io/) — cliente Python AMQP.
- [Repositório da disciplina](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real) — diretrizes do professor.

---

### Registro dos testes e revisão cruzada

**Testado pelo autor em 29/11/2026:** Docker Engine 29.9.2; Docker Compose 5.6.1; RabbitMQ 4.4.1 / Erlang 29.1.3; Windows PowerShell 5.1. Evidências no histórico da atividade: servidor saudável; 5 publicações/ACK; dois consumidores (3+2); falha do consumidor e reentrega; Direct (2+1); Topic (2+2); Docker Compose unificado e revalidação dos testes. **Estes resultados foram fornecidos pelo autor; o pacote aqui reconstruído ainda precisa ser executado integralmente após ser copiado para o diretório final.**

**Revisão por colega:** pendente. Use o arquivo [`REVISAO-CRUZADA.md`](REVISAO-CRUZADA.md), com identificação do revisor, SO, versões, resultados de cada experimento, problemas e correções. Não preencher como aprovado sem realmente executar os testes.

**GitHub e índice da turma:** enviar apenas a pasta `tutoriais/filas/rabbitmq/` em commits pequenos para a branch `tutorial-rabbitmq-josecleber`; registrar no Pull Request `Closes #32` e marcar o checklist do professor somente quando cumprido. Atualizar a tabela em `tutoriais/README.md` **na mesma branch** com a entrada `Filas | RabbitMQ — issue #32 | Um computador, Docker Compose`; **não substituir o índice inteiro**, pois ele contém trabalhos de colegas. O professor exige commits semanais no histórico do repositório; novos commits devem refletir mudanças reais e em datas reais, nunca histórico artificial.

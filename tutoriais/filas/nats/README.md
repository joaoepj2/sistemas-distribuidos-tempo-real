# NATS: comunicação assíncrona com Publish/Subscribe e JetStream

**Autor:** Jmzaiden16 · **Issue:** [#34](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/issues/34) · **Testado em:** 29/11/2026 (Windows PowerShell 5.1, Docker 29.9.2, Docker Compose v5.6.1; registros fornecidos pelo autor)  
**Versões fixas:** NATS Server 2.15.3 · Python 3.12.16-slim · nats-py 2.11.0.

## 1. Visão geral

NATS é um middleware leve de comunicação assíncrona. Um serviço publica uma mensagem em um **assunto (subject)** sem precisar conhecer a localização dos serviços assinantes. O servidor distribui a mensagem aos assinantes ativos. Com **JetStream**, o servidor pode guardar mensagens em disco e permitir seu processamento posterior.

```text
                             +-----------------+       +----------------+
Publicador Python ----------> | NATS Server     | ----> | Assinante A    |
    5 mensagens              | subject:        | ----> | Assinante B    |
                             | eventos.*       |       +----------------+
                             |                 |
                             | JetStream       | ---> consumidor posterior
                             | streams em disco| ---> consumidor que falha/retorna
                             +-----------------+
                                   volume Docker
```

**Alternativas:** RabbitMQ (filas AMQP e roteamento), Kafka/Redpanda (logs de eventos), MQTT (comunicação IoT). NATS é útil para eventos leves e comunicação entre microsserviços. Um NATS único, como neste tutorial, **não é altamente disponível**: se o servidor cair, o NATS Core ficará indisponível. JetStream local não substitui um cluster replicado nem oferece processamento exatamente uma vez por padrão.

## 2. Conceitos mínimos

| Termo | Significado neste laboratório |
|---|---|
| Broker/servidor | Processo NATS que recebe e distribui mensagens |
| Publicador (*publisher*) | Cliente Python que envia mensagens |
| Assinante (*subscriber*) | Cliente Python que escuta um assunto |
| Subject | Nome lógico do canal, como `eventos.notificacoes` |
| NATS Core | Pub/Sub sem armazenamento histórico por padrão |
| Stream | Coleção persistente de mensagens gerenciada pelo JetStream |
| Consumidor durável | Estado de consumo e confirmações preservado pelo JetStream |
| ACK | Confirmação de processamento; sem ACK, pode haver reentrega |

## 3. Pré-requisitos

- Docker Desktop com Docker Compose (Windows 10/11 ou macOS) ou Docker Engine + Compose (Linux). No Windows, manter Docker Desktop em modo de contêineres Linux.
- Terminal PowerShell 5.1+ ou shell compatível. **Python não precisa ser instalado no host.**
- Internet na primeira execução para baixar imagens; depois podem ser reutilizadas do cache local.
- Recomendação prática de laboratório: **2 GB de RAM disponíveis** e **1 GB de espaço livre** para imagens e volumes. São valores de planejamento, **não medições de consumo**.
- Portas: todas vinculadas apenas a `127.0.0.1` para uso local.

| Porta no computador | Porta no contêiner | Finalidade |
|---|---|---|
| `4224/tcp` | `4222/tcp` | Clientes NATS (pode ajustar `NATS_PORT`) |
| `8224/tcp` | `8222/tcp` | API HTTP de monitoramento (pode ajustar `MONITOR_PORT`) |

Os programas em contêineres usam `nats://nats:4222` dentro da rede `rede_nats`, independentemente das portas externas.

## 4. Instalação

Abra o terminal na pasta **deste tutorial** (`tutoriais/mensageria/nats/`):

```powershell
Copy-Item .env.example .env     # PowerShell; no Linux/macOS: cp .env.example .env
docker compose config --quiet
docker compose up -d
docker compose build publicador assinante
docker compose ps
```

**Esperado:** `nats` com estado `Up`. Veja os logs e o monitoramento:

```powershell
docker compose logs --tail 30 nats
```

Logs devem conter `Starting JetStream` e `Server is ready`. No navegador, abra [http://localhost:8224/varz](http://localhost:8224/varz); o endpoint retorna JSON com dados do servidor. `/jsz` mostra informações do JetStream. A interface é uma API de monitoramento, **não** um painel gráfico como o RabbitMQ.

## 5. Configuração

- `docker-compose.yml`: utiliza imagem fixa `nats:2.15.3`, ativa `--jetstream`, mapeia rede própria `rede_nats` e volume nomeado `nats_dados`; `--http_port=8222` habilita monitoramento.
- `.env.example`: personaliza **apenas** portas externas (`NATS_PORT` e `MONITOR_PORT`); `.env` é ignorado pelo Git. Se houver conflito no computador, altere as portas de `.env`.
- `Dockerfile.app`: instala `nats-py==2.11.0` sobre `python:3.12.16-slim`. A mesma base executa quatro programas didáticos.
- `publicador.py` e `assinante.py`: usam NATS Core e o assunto `eventos.notificacoes`; cada assinante ativo recebe as cinco publicações.
- `jetstream.py`: usa o stream `LAB_EVENTOS`, assunto `lab.eventos` e consumidor durável `processador-lab`.
- `falha.py`: usa outro stream (`LAB_FALHAS`), consumidor durável `recuperador-lab` e prazo de ACK de cinco segundos.
- `profiles: ["manual"]`: `docker compose up -d` inicia só o servidor; os clientes são executados sob demanda com `docker compose run --rm`, evitando que um consumidor bloqueie a inicialização.

**Segurança:** este laboratório não configura autenticação. As portas expostas ficam restritas ao próprio computador (`127.0.0.1`). Não publique este serviço em uma rede externa sem TLS, credenciais e regras de acesso.

## 6. Demonstração

A demonstração oficial de **15 minutos** está detalhada em [`roteiro-demo.md`](roteiro-demo.md). Abaixo estão os comandos reprodutíveis.

### Experimento A — Publish/Subscribe (NATS Core)

**Abra três terminais na pasta do tutorial.** Primeiro inicie e mantenha abertos os assinantes:

Terminal A:
```powershell
docker compose run --rm assinante python -u assinante.py A
```
Terminal B:
```powershell
docker compose run --rm assinante python -u assinante.py B
```

Somente após **ambos** exibirem `Aguardando mensagens...`, inicie o publicador no terceiro terminal:

```powershell
docker compose run --rm publicador python -u publicador.py
```

**Esperado:** o publicador exibe `Enviada: Notificacao numero 1` até `5` e encerra; **A e B** exibem as cinco mensagens e `Concluido.`. Se executar o publicador antes de algum assinante, esse assinante pode perder mensagens: isso é a característica do Core, não um erro no servidor.

### Experimento B — JetStream: publicar antes de consumir

**Recomendação:** faça B e C **uma vez** em um volume novo (veja a seção 9 para reinício exclusivo do projeto).

```powershell
docker compose run --rm publicador python -u jetstream.py publicar
docker compose run --rm assinante python -u jetstream.py consumir
```

**Esperado:** cinco publicações com sequências `1` a `5`; depois cinco recuperações `Evento persistente 1` a `5`, com ACK e `Total recebido: 5`. O consumidor foi iniciado **após** a publicação, mostrando desacoplamento no tempo.

### Experimento C — falha e reentrega sem ACK

```powershell
docker compose run --rm publicador python -u falha.py publicar
docker compose run --rm assinante python -u falha.py falhar
docker compose run --rm assinante python -u falha.py recuperar
```

**Esperado:** publicação sequência `1`; o modo `falhar` recebe a mensagem e encerra **propositadamente com código 1** sem ACK; o modo `recuperar` recebe a **mesma** mensagem e exibe `ACK confirmado pelo servidor.`. O Docker pode mostrar uma recomendação de depuração por causa do código 1: neste teste, isso é esperado.

## 7. Verificação e teste de falhas

Verifique a integridade do servidor:

```powershell
docker compose ps
docker compose logs --tail 20 nats
```

Os três experimentos validam, respectivamente: **distribuição para dois clientes**, **persistência para consumidor posterior** e **reentrega após falha sem ACK**. O JetStream oferece, nesse cenário, semântica de entrega **pelo menos uma vez**: em caso de falha, duplicatas podem ocorrer; consumidores reais devem ser idempotentes.

**Limitações do teste:** o encerramento é do **consumidor**, e não uma falha do servidor NATS; o volume mantém dados entre reinícios do contêiner, mas **não** há prova de tolerância a perda física de nó, nem de alta disponibilidade ou replicação. Os ACKs são registrados nos próprios logs dos programas.

**Repetição:** como os consumidores duráveis mantêm histórico, uma segunda execução pode recuperar outras mensagens, nenhuma mensagem, ou terminar com timeout. Para reproduzir exatamente as saídas iniciais, reinicie **somente este projeto** conforme a seção 9 e execute B e C novamente.

## 8. Problemas comuns

| Sintoma | Causa provável e solução |
|---|---|
| `port is already allocated` | Outra aplicação ocupa `4224` ou `8224`; altere `.env` e execute `docker compose up -d`. |
| `ConnectionRefusedError` | NATS ainda não iniciou; verifique `docker compose ps`, `docker compose logs nats` e tente novamente. |
| Assinante recebe menos de cinco mensagens | Publicador iniciado antes do assinante; inicie os dois assinantes e **só depois** publique. |
| `TimeoutError` no `fetch` | Consumidor durável já confirmou tudo, ou não houve publicação; reinicie somente o volume do tutorial para repetir o experimento do zero. |
| `docker compose run ... falhar` retorna erro | Código `1` é **intencional**; confira `[FALHA] Encerrando sem enviar ACK.` e execute `recuperar`. |
| `docker compose` não encontrado | Instale/ative o plugin Compose; verifique `docker compose version`. |
| `.env` ausente | Copie `.env.example` para `.env`; valores padrão permitem iniciar mesmo sem ele. |
| A imagem não é baixada | Verifique internet/proxy; em sala, tenha as imagens previamente baixadas como plano B. |

**Ocorrência real no teste:** no modo `falhar`, Docker Desktop exibiu sugestão de usar Gordon para depurar. A causa foi a chamada intencional `os._exit(1)` e não um erro inesperado no servidor.

## 9. Limpeza

**Atenção:** os comandos abaixo devem ser executados **na pasta deste tutorial**. O nome do projeto é `nats-tutorial-jmzaiden16`; não confundir com `nats-lab-jmzaiden16` ou com os laboratórios RabbitMQ/BioIoT.

Parar e remover apenas os contêineres e a rede deste tutorial, **preservando mensagens armazenadas**:

```powershell
docker compose down
```

Apagar também o **volume de dados deste tutorial** (irreversível; use para reiniciar os experimentos JetStream do zero):

```powershell
docker compose down -v
docker compose up -d
```

A primeira opção é para limpeza sem perda de dados; a segunda é indicada apenas se você **quiser apagar** as mensagens e ACKs de `LAB_EVENTOS` e `LAB_FALHAS`. Não use `docker volume prune` nem remova volumes de outros projetos.

## 10. Referências

- [Diretrizes da disciplina — Sistemas Distribuídos e de Tempo Real](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/blob/main/README.md), consultadas em 29/11/2026.
- [NATS Docs — Core NATS](https://docs.nats.io/nats-concepts/core-nats), consultada em 29/11/2026.
- [NATS Docs — JetStream](https://docs.nats.io/nats-concepts/jetstream), consultada em 29/11/2026.
- [NATS Docs — JetStream Consumers](https://docs.nats.io/nats-concepts/jetstream/consumers), consultada em 29/11/2026.
- [nats.py — cliente Python](https://github.com/nats-io/nats.py), versão utilizada `2.11.0`.
- [Docker Compose — documentação oficial](https://docs.docker.com/compose/), consultada em 29/11/2026.

---

**Evidências fornecidas pelo autor (29/11/2026):** servidor NATS 2.15.3 pronto; assinantes A/B receberam 5 mensagens cada; JetStream publicou 5 e recuperou 5 com ACK; falha provocada e reentrega com ACK final. **Capturas de tela ainda devem ser adicionadas em `imagens/`**. Uma execução independente por outro aluno e a revisão cruzada são pendências antes da aprovação da entrega.

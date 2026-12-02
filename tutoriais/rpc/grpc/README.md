# gRPC: chamada remota de procedimento entre serviços

Tutorial da disciplina de Sistemas Distribuídos e de Tempo Real. Reserva do tema: [issue #50](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/issues/50).

| | |
| --- | --- |
| **Software** | gRPC: servidor em Python (`grpcio` 1.71.0) e cliente em Go (`grpc-go` 1.72.0), com Protocol Buffers 3 |
| **Problema distribuído** | Um serviço chamar uma função de outro serviço, em outra máquina e em outra linguagem, como se fosse local |
| **Nós** | 2 réplicas do servidor e 1 cliente (3 contêineres), mais o `grpcurl` sob demanda |
| **Roteiro guiado** | Cerca de 15 minutos, do zero até as falhas ([roteiro-demo.md](roteiro-demo.md)) |
| **Testado em** | 02/12/2026, Docker Desktop (Engine 29.9.2) no Windows 10, a partir de cache vazio: 129 s até os 3 contêineres ficarem saudáveis; todos os testes da seção 7 refeitos e registrados nas capturas de tela em [`imagens/`](imagens/) |
| **Autor** | [@luizferraresso](https://github.com/luizferraresso) |

---

## 1. Visão geral

### Que problema o gRPC resolve

Num sistema distribuído, um serviço precisa pedir algo a outro: o carrinho de compras pergunta o preço ao serviço de catálogo, o serviço de pedidos pede ao de pagamentos que cobre um cartão. A forma mais natural de pensar nisso é uma **chamada de função**: `preco = catalogo.ConsultarPreco(produto)`. O problema é que a função está **em outro processo, em outra máquina, talvez escrita em outra linguagem**, e entre os dois há uma rede que atrasa, perde pacotes e cai.

**RPC** (*Remote Procedure Call*, chamada remota de procedimento) é a ideia de esconder essa rede atrás de uma chamada de função. O **gRPC** é a implementação moderna dessa ideia, criada no Google e hoje mantida pela CNCF:

1. **Um contrato escrito antes do código.** A API é descrita num arquivo `.proto` (serviços, funções e mensagens). Dele, um gerador produz o código do cliente e do servidor em mais de dez linguagens. Python e Go se entendem porque os dois foram gerados do mesmo contrato.
2. **Formato binário e compacto.** As mensagens viajam em Protocol Buffers, menores e mais rápidas de processar que JSON.
3. **HTTP/2 por baixo.** Uma única conexão TCP carrega muitas chamadas simultâneas e permite *streaming* (várias respostas para um pedido).
4. **Ferramentas para a parte difícil da rede:** prazo máximo por chamada (*deadline*), códigos de erro padronizados, verificação de saúde e balanceamento entre réplicas feito pelo próprio cliente.

O ponto que interessa à disciplina: **a chamada parece local, mas não é.** Ela pode demorar, falhar no meio ou ir para uma réplica que acabou de cair. Este tutorial mostra o gRPC funcionando e, principalmente, o que acontece quando a rede ou um servidor falha.

### Arquitetura da demonstração

```mermaid
flowchart LR
    P[proto/laboratorio.proto<br/>contrato único]
    P -. gera código .-> C
    P -. gera código .-> S1
    P -. gera código .-> S2

    C[cliente<br/>Go<br/>round_robin + health check]

    subgraph Réplicas [Réplicas do servidor - Python]
        S1[servidor-1<br/>:15051 no hospedeiro]
        S2[servidor-2<br/>:15052 no hospedeiro]
    end

    C -- "HTTP/2 + Protobuf<br/>chamada 1, 3, 5..." --> S1
    C -- "chamada 2, 4, 6..." --> S2
    G[grpcurl<br/>hospedeiro ou outra máquina] -- "Saudar(nome)" --> S2
```

O cliente mantém **uma conexão aberta com cada réplica** e alterna as chamadas entre elas (*round robin*). Ele também acompanha a saúde de cada uma: se uma réplica avisa que vai sair, ou se a conexão com ela cai, o cliente passa a usar só a outra, e volta a usá-la sozinho quando ela retorna.

### Alternativas e quando não usar

| Opção | Quando faz sentido |
| --- | --- |
| **gRPC** (este tutorial) | Comunicação entre serviços internos (microsserviços), com muitas chamadas, várias linguagens e necessidade de contrato rígido e baixa latência |
| **REST com JSON** | APIs públicas, consumidas por navegadores e por terceiros; fácil de testar com `curl` e de ler a olho nu |
| **GraphQL** | O cliente (geralmente um front-end) precisa escolher quais campos quer, juntando dados de várias fontes numa só consulta |
| **Filas e mensageria** (RabbitMQ, Kafka, NATS) | Quem envia não precisa da resposta na hora, ou o destinatário pode estar fora do ar: desacoplamento no tempo |
| **Apache Thrift, Cap'n Proto** | Mesmo modelo do gRPC (IDL + código gerado), com ecossistemas menores |

**Quando não usar gRPC:**

- **Direto do navegador.** Navegadores não expõem o HTTP/2 do jeito que o gRPC precisa; é preciso um tradutor (gRPC-Web + proxy Envoy). Para front-end, REST ou GraphQL costumam ser mais simples.
- **Quando o chamador não pode esperar.** RPC é **síncrono**: se o servidor está fora do ar, a chamada falha na hora. Se a mensagem precisa ser entregue mesmo com o destino desligado, use uma fila.
- **APIs para humanos explorarem.** O formato binário não se lê a olho nu e exige ferramentas como o `grpcurl`.

---

## 2. Conceitos mínimos

| Termo | O que é |
| --- | --- |
| **RPC** | Chamada remota de procedimento: chamar uma função que roda em outro processo ou máquina como se fosse local. |
| **IDL e arquivo `.proto`** | *Interface Definition Language*: a linguagem neutra em que o contrato é escrito. No gRPC, o `.proto` declara os **serviços** (conjuntos de funções) e as **mensagens** (estruturas de dados). |
| **Protocol Buffers (Protobuf)** | O formato binário das mensagens. Cada campo tem um **número** (`string nome = 1;`) que é o que viaja na rede, não o nome. Por isso campos novos podem ser acrescentados sem quebrar quem usa a versão antiga. |
| **Stub** | O código gerado do lado do cliente. É um objeto com os mesmos métodos do serviço; chamar `stub.Saudar(...)` serializa o pedido, envia, espera e desserializa a resposta. |
| **RPC unária e streaming** | Unária: um pedido, uma resposta (`Saudar`). Com *streaming*: um dos lados envia uma sequência de mensagens pela mesma chamada (`ContagemRegressiva`, em que o servidor envia vários números). |
| **Deadline** | O prazo máximo de uma chamada, definido pelo cliente. Ele viaja até o servidor, que pode desistir do trabalho se o cliente já não espera mais. Estourou: `DEADLINE_EXCEEDED`. |
| **Código de status** | O resultado padronizado de toda chamada, igual em todas as linguagens: `OK`, `INVALID_ARGUMENT`, `DEADLINE_EXCEEDED`, `UNAVAILABLE` (servidor inalcançável) etc. |
| **Resolvedor e balanceador** | Do lado do cliente, o **resolvedor** descobre quais endereços existem para um nome (DNS, lista fixa, Consul...). O **balanceador** escolhe para qual deles vai cada chamada (`pick_first`, `round_robin`...). |

---

## 3. Pré-requisitos

| Item | Requisito |
| --- | --- |
| **Sistema operacional** | Linux (referência), Windows 10/11 com Docker Desktop (WSL 2) ou macOS com Docker Desktop. Testado em Windows 10. |
| **Docker** | Docker Engine 24 ou mais novo, com o plugin Docker Compose v2 (`docker compose`, com espaço). |
| **Memória** | Cerca de **50 MiB** com tudo rodando (medido: 21 MiB por servidor e 6 MiB o cliente). O build usa por volta de 1 GiB. |
| **Disco** | Cerca de **1 GB** para as imagens base e o cache de build. Imagens finais: servidor 244 MB, cliente 36 MB, grpcurl 40 MB. |
| **Rede** | Internet só no primeiro `docker compose up --build` (baixa as imagens base e as dependências). Depois, tudo funciona sem rede. |
| **Tempo de subida** | Cerca de 2 minutos na primeira vez; menos de 10 segundos depois que as imagens existem. |

Não é preciso instalar Python, Go nem o compilador `protoc`: tudo isso roda dentro dos contêineres de build.

### Portas

| Porta no hospedeiro | Contêiner | Porta interna | Uso |
| --- | --- | --- | --- |
| **15051** | `grpc-servidor-1` | 50051 | gRPC da réplica 1 (para chamar do notebook ou de outra máquina) |
| **15052** | `grpc-servidor-2` | 50051 | gRPC da réplica 2 |

A porta 50051 é a convencional do gRPC, mas no hospedeiro foi trocada por 15051 e 15052: no Windows ela costuma cair numa faixa reservada pelo Hyper-V (ver [seção 8](#8-problemas-comuns)). As portas podem ser mudadas no `.env`.

---

## 4. Instalação

### Via Docker Compose (obrigatória)

```bash
git clone https://github.com/joaoepj2/sistemas-distribuidos-tempo-real.git
cd sistemas-distribuidos-tempo-real/tutoriais/rpc/grpc

# Opcional: só se quiser mudar portas, nome do cliente ou fuso horário
cp .env.example .env

docker compose up -d --build
```

O `--build` constrói as duas imagens do projeto. Durante o build, o código de Python e o de Go são **gerados a partir do `.proto`**; nenhum código gerado fica no repositório.

**Verificação:** os três contêineres devem estar de pé e os dois servidores, `healthy`.

```bash
docker compose ps --format 'table {{.Name}}\t{{.Status}}\t{{.Ports}}'
```

Saída esperada:

```text
NAME              STATUS                   PORTS
grpc-cliente      Up 5 seconds
grpc-servidor-1   Up 11 seconds (healthy)  0.0.0.0:15051->50051/tcp, [::]:15051->50051/tcp
grpc-servidor-2   Up 11 seconds (healthy)  0.0.0.0:15052->50051/tcp, [::]:15052->50051/tcp
```

O `healthy` não é um simples "o processo existe": o Docker faz uma chamada gRPC real ao serviço de saúde do servidor ([`servidor/saude.py`](servidor/saude.py)).

**Verificação 2:** o cliente já está fazendo uma chamada por segundo, alternando entre as réplicas.

```bash
docker compose logs -f cliente      # Ctrl+C para sair
```

```text
grpc-cliente  | 17:00:35 #003 OK   servidor-1           1ms  atendimento nº 2 (python)
grpc-cliente  | 17:00:36 #004 OK   servidor-2           1ms  atendimento nº 2 (python)
grpc-cliente  | 17:00:37 #005 OK   servidor-1           1ms  atendimento nº 3 (python)
grpc-cliente  | 17:00:38 #006 OK   servidor-2           1ms  atendimento nº 3 (python)
```

![Subida do ambiente: build das imagens, os dois servidores healthy e o cliente iniciado](imagens/01-ambiente-saudavel.png)

### Instalação nativa (opcional)

Para rodar fora do Docker, por exemplo para estudar o código:

```bash
# Servidor (Python 3.12)
python -m venv .venv && source .venv/bin/activate     # Windows: .venv\Scripts\activate
pip install -r servidor/requirements.txt
python -m grpc_tools.protoc -I proto --python_out=servidor --grpc_python_out=servidor proto/laboratorio.proto
python servidor/servidor.py                            # ouve na porta 50051

# Cliente (Go 1.24 + protoc + plugins de Go)
go install google.golang.org/protobuf/cmd/protoc-gen-go@v1.36.6
go install google.golang.org/grpc/cmd/protoc-gen-go-grpc@v1.5.1
cd cliente && mkdir -p laboratoriopb
protoc -I ../proto --go_out=laboratoriopb --go_opt=paths=source_relative \
  --go-grpc_out=laboratoriopb --go-grpc_opt=paths=source_relative ../proto/laboratorio.proto
go run . saudar -alvo localhost:50051
```

---

## 5. Configuração

### Estrutura da pasta

```text
tutoriais/rpc/grpc/
├── README.md              # este tutorial
├── roteiro-demo.md        # roteiro guiado de 15 minutos, com saídas esperadas
├── docker-compose.yml     # 2 servidores + cliente + grpcurl
├── .env.example           # portas, nome do cliente e fuso (sem segredos)
├── proto/
│   └── laboratorio.proto  # o contrato: única fonte da verdade da API
├── servidor/              # Python
│   ├── Dockerfile         # instala o grpcio e gera o código a partir do .proto
│   ├── requirements.txt   # versões fixas das bibliotecas gRPC
│   ├── servidor.py        # implementação do serviço
│   └── saude.py           # health check usado pelo Docker
├── cliente/               # Go
│   ├── Dockerfile         # gera o código a partir do .proto e compila
│   ├── go.mod, go.sum     # dependências com versões travadas
│   └── main.go            # cliente: round_robin, deadline, streaming
└── imagens/              # capturas de tela de cada etapa (01 a 09)
```

### O contrato: `proto/laboratorio.proto`

```proto
package sdtr.laboratorio.v1;

service Laboratorio {
  rpc Saudar (SaudacaoRequest) returns (SaudacaoReply);                     // unária
  rpc ContagemRegressiva (ContagemRequest) returns (stream ContagemReply);  // streaming
}

message SaudacaoRequest {
  string nome = 1;
  string linguagem_cliente = 2;
  int32 atraso_ms = 3;           // pede ao servidor para demorar: testa o deadline
}
```

- **`package ... .v1`**: entra no nome completo do serviço (`sdtr.laboratorio.v1.Laboratorio`). Uma futura versão incompatível vira `v2`, e os clientes antigos continuam funcionando com a `v1`.
- **Os números dos campos** (`= 1`, `= 2`) são o que vai pela rede. Regra de ouro: **nunca reutilize nem renumere** um campo. Acrescentar campos novos é seguro, porque quem não os conhece os ignora.
- **`stream`** na resposta torna a RPC de *streaming* do servidor.
- O campo `atraso_ms` existe só para a demonstração: deixa o cliente pedir ao servidor que demore e assim estourar o deadline.

### O servidor: `servidor/servidor.py`

O essencial em poucas linhas:

```python
servidor = grpc.server(futures.ThreadPoolExecutor(max_workers=10))  # até 10 chamadas ao mesmo tempo
pb_grpc.add_LaboratorioServicer_to_server(Laboratorio(), servidor)  # o nosso serviço
health_pb2_grpc.add_HealthServicer_to_server(saude, servidor)       # serviço padrão de saúde
reflection.enable_server_reflection(...)                            # permite ao grpcurl descobrir a API
servidor.add_insecure_port("[::]:50051")                            # sem TLS (ver abaixo)
```

- **Health checking (`grpc.health.v1`)** é um serviço padrão do gRPC. O cliente Go o acompanha para saber se pode mandar chamadas para esta réplica, e o Docker o usa no `healthcheck`.
- **Reflection** expõe a descrição da API. Sem ela, o `grpcurl` precisaria receber o arquivo `.proto`.
- **Desligamento elegante.** Ao receber `SIGTERM` (`docker compose stop`), o servidor marca a si mesmo como `NOT_SERVING`, espera 1 s para os clientes perceberem, deixa terminar as chamadas em andamento (até 5 s) e só então fecha. Um `SIGKILL` (`docker compose kill`) pula tudo isso: é a falha de verdade.
- **Erros são códigos de status**, não exceções da linguagem: `context.abort(grpc.StatusCode.INVALID_ARGUMENT, "...")` chega ao cliente Go como `codes.InvalidArgument`.

### O cliente: `cliente/main.go`

O comportamento distribuído do cliente vem de três configurações:

```go
const configServico = `{
  "loadBalancingConfig": [{"round_robin": {}}],
  "healthCheckConfig": {"serviceName": "sdtr.laboratorio.v1.Laboratorio"}
}`
```

- **`round_robin`**: abre uma conexão com **cada** réplica e alterna as chamadas entre as que estão prontas. O padrão do gRPC é `pick_first`, que manda tudo para a primeira réplica que responder.
- **`healthCheckConfig`**: o cliente assina o serviço de saúde de cada réplica e para de usar a que disser `NOT_SERVING`, **antes** de a conexão cair. É isso que zera os erros no desligamento elegante.
- **Backoff de reconexão** (`WithConnectParams`): quando uma réplica cai, o cliente tenta reconectar a cada 0,5 s, crescendo até no máximo 3 s. O padrão do gRPC chega a 120 s, e uma réplica que voltasse demoraria a ser usada na demonstração.

**De onde vêm os endereços: o resolvedor `lista`.** O alvo é `lista:///servidor-1:50051,servidor-2:50051`. `lista` é um resolvedor de nomes de cerca de 20 linhas, escrito neste tutorial: ele entrega ao gRPC a lista fixa de réplicas. O gRPC permite trocar o resolvedor; é assim que ele se integra a DNS, Consul, etcd ou Kubernetes. O primeiro plano era usar o DNS do Docker (`dns:///servidores:50051`), mas ele falhou na volta de uma réplica: a explicação está na [seção 8](#8-problemas-comuns).

**Deadline em cada chamada:**

```go
ctxChamada, cancelar := context.WithTimeout(ctx, *prazo)   // padrão: 2 s
resp, err := cliente.Saudar(ctxChamada, &pb.SaudacaoRequest{...})
```

### O ambiente: `docker-compose.yml`

- **Build com contexto na pasta do tutorial**, para os dois Dockerfiles enxergarem `proto/`.
- **Versões fixas** em tudo: `python:3.12.10-slim-bookworm`, `golang:1.24.2-alpine3.21`, `alpine:3.21.3`, `fullstorydev/grpcurl:v1.9.3`, bibliotecas no `requirements.txt` e no `go.sum`.
- **`restart: "no"`** nos servidores: uma réplica derrubada na demonstração fica no chão até ser religada à mão.
- **Rede própria `sdtr-grpc`**, em que os contêineres se acham pelo nome. As duas réplicas compartilham o apelido `servidores`, usado pelo `grpcurl`.
- **Sem volumes:** o serviço não guarda estado (o contador de atendimentos fica em memória e zera quando a réplica reinicia, o que ajuda a ver na saída que ela reiniciou).

### Segurança: por que não há TLS

Este laboratório usa conexões **sem criptografia** (`add_insecure_port`, `insecure.NewCredentials()`, `grpcurl -plaintext`), o que é aceitável só numa rede de laboratório. Em produção, o gRPC deve usar TLS (`grpc.ssl_server_credentials` no Python, `credentials.NewTLS` no Go), e entre serviços internos o comum é **mTLS**, em que cliente e servidor apresentam certificados. Também não há autenticação; ela costuma ir nos **metadados** da chamada (por exemplo, um token no cabeçalho `authorization`).

---

## 6. Demonstração

O roteiro passo a passo, com comandos, saídas esperadas e tempo de cada etapa, está em **[roteiro-demo.md](roteiro-demo.md)**. Ele foi pensado para quem reproduz o tutorial sozinho, do zero, em cerca de 15 minutos:

| Etapa | Tempo | O que se vê |
| --- | --- | --- |
| **1. Subir** | 3 min | `docker compose up` e os dois servidores `healthy`; o `grpcurl` descobre a API por reflection, sem o `.proto`. |
| **2. Funcionar** | 6 min | O cliente Go alterna as chamadas entre as réplicas Python; uma chamada feita de fora do Docker, com JSON; a contagem regressiva por streaming; um deadline estourado. |
| **3. Falhar** | 6 min | `stop` de uma réplica sem nenhum erro; `kill` da réplica que atende um stream, que quebra com `UNAVAILABLE`; `kill` das duas, com falha imediata e recuperação automática quando elas voltam. |

Cada etapa tem a captura de tela correspondente na [seção 7](#7-verificação-e-teste-de-falhas).

**Conceito da disciplina:** uma chamada remota parece uma chamada de função, mas a rede está no meio. Por isso o gRPC tem deadline, códigos de status, health check e balanceamento no cliente. Replicar o servidor dá **disponibilidade**, mas o RPC é **síncrono**: sem nenhuma réplica viva, a chamada falha na hora. Uma fila guardaria a mensagem para depois, que é a diferença entre **acoplamento no tempo** e **desacoplamento**.

---

## 7. Verificação e teste de falhas

Todos os comandos abaixo rodam na pasta do tutorial, com o ambiente de pé. As saídas são as obtidas no teste de 02/12/2026.

> Use `docker compose exec cliente cliente ...` para comandos extras do cliente, e **não** `docker compose run cliente ...`: o `run` religa as réplicas que você derrubou (ver [seção 8](#8-problemas-comuns)).

### 7.1 A API é descoberta sem o `.proto` (reflection)

```bash
docker compose run --rm grpcurl -plaintext servidores:50051 list
```

```text
grpc.health.v1.Health
grpc.reflection.v1alpha.ServerReflection
sdtr.laboratorio.v1.Laboratorio
```

```bash
docker compose run --rm grpcurl -plaintext servidor-1:50051 describe sdtr.laboratorio.v1.Laboratorio
```

```text
sdtr.laboratorio.v1.Laboratorio is a service:
service Laboratorio {
  rpc ContagemRegressiva ( .sdtr.laboratorio.v1.ContagemRequest ) returns ( stream .sdtr.laboratorio.v1.ContagemReply );
  rpc Saudar ( .sdtr.laboratorio.v1.SaudacaoRequest ) returns ( .sdtr.laboratorio.v1.SaudacaoReply );
}
```

![grpcurl lista os serviços e descreve a API usando reflection](imagens/02-reflection-grpcurl.png)

### 7.2 Chamada de fora do Docker (do hospedeiro ou de outra máquina)

Do próprio computador, sem instalar nada além do Docker. Para chamar a partir de outra máquina da rede, troque `host.docker.internal` pelo IP do computador que roda o ambiente:

```bash
docker run --rm fullstorydev/grpcurl:v1.9.3 -plaintext -d '{"nome":"Maria"}' \
  host.docker.internal:15052 sdtr.laboratorio.v1.Laboratorio/Saudar
```

```json
{
  "mensagem": "Olá, Maria! Quem responde é servidor-2.",
  "servidor": "servidor-2",
  "linguagem_servidor": "python",
  "atendimentos": "46"
}
```

Repare: o cliente é o `grpcurl` (escrito em Go), falando JSON com o usuário e Protobuf com o servidor Python. No Windows PowerShell, escape as aspas do JSON: `-d '{\"nome\":\"Maria\"}'` (testado no PowerShell 5.1). No Linux com Docker Engine, se `host.docker.internal` não resolver, acrescente `--add-host=host.docker.internal:host-gateway` ao `docker run`.

![Chamadas feitas do hospedeiro às portas 15051 e 15052, cada uma atendida por uma réplica](imagens/03-chamada-externa.png)

### 7.3 Round robin

```bash
docker compose exec cliente cliente saudar -vezes 4 -intervalo 0s
```

```text
cliente Go -> lista:///servidor-1:50051,servidor-2:50051 | round_robin | deadline 2s por chamada
17:02:39 #001 OK   servidor-1           4ms  atendimento nº 65 (python)
17:02:39 #002 OK   servidor-2           1ms  atendimento nº 64 (python)
17:02:39 #003 OK   servidor-1           1ms  atendimento nº 66 (python)
17:02:39 #004 OK   servidor-2           1ms  atendimento nº 65 (python)
--- resumo
servidor-1   2 chamadas
servidor-2   2 chamadas
erros        0 chamadas
```

![Log do cliente: as chamadas alternam entre servidor-1 e servidor-2](imagens/04-round-robin.png)

Nas primeiras chamadas de um cliente recém-iniciado, pode acontecer de todas irem para a mesma réplica: o `round_robin` só usa as conexões já prontas, e a segunda ainda está sendo aberta.

### 7.4 Deadline estourado

O cliente pede ao servidor que demore 3 s, mas só espera 1 s:

```bash
docker compose exec cliente cliente saudar -vezes 2 -intervalo 0s -atraso 3s -prazo 1s
```

```text
16:54:51 #001 ERRO DeadlineExceeded      1s  context deadline exceeded
16:54:52 #002 ERRO DeadlineExceeded  1.001s  context deadline exceeded
```

E no servidor (`docker compose logs servidor-1 servidor-2`), o deadline que viajou com a chamada:

```text
grpc-servidor-2  | 16:54:53 [servidor-2] pedido #12 de cliente-go: o cliente desistiu (deadline) antes da resposta
```

![Deadline de 1 s estourado no cliente e o aviso correspondente nos dois servidores](imagens/05-deadline.png)

### 7.5 Erro de validação (código de status entre linguagens)

```bash
docker compose exec cliente cliente saudar -vezes 1 -nome " "
```

```text
16:55:01 #001 ERRO InvalidArgument      3ms  o campo 'nome' é obrigatório
```

O `context.abort(grpc.StatusCode.INVALID_ARGUMENT, ...)` do Python chegou ao Go como `codes.InvalidArgument`.

### 7.6 Falhas: o que acontece com cada tipo de queda

Deixe `docker compose logs -f cliente` aberto em um terminal e, em outro:

| Cenário | Comando | O que o cliente mostrou |
| --- | --- | --- |
| **A. Desligamento elegante** | `docker compose stop servidor-1` | **Nenhum erro.** O servidor avisou `NOT_SERVING` pelo health check, o cliente parou de mandar chamadas para ele, e só depois a conexão fechou. |
| A. Volta | `docker compose start servidor-1` | A réplica voltou ao rodízio cerca de 4 s depois do `start` (tempo de subir o Python), com `atendimento nº 1`: o contador zerou porque o estado estava em memória. |
| **B. Queda abrupta sem chamada em curso** | `docker compose kill servidor-2` | **Nenhum erro.** Matar o contêiner derruba a conexão TCP, o cliente percebe na hora e usa só o servidor-1. |
| **C. Queda das duas réplicas** | `docker compose kill servidor-1 servidor-2` | Toda chamada falha **imediatamente** com `Unavailable`: RPC é síncrono, não há onde guardar o pedido. |
| C. Volta | `docker compose start servidor-1 servidor-2` | O cliente, que continuou tentando reconectar, voltou a ter sucesso sozinho, sem reiniciar. |

Cenário A na tela: à esquerda, os logs (sem as linhas `pedido #`); à direita, os comandos. Entre o `SIGTERM` e a volta do servidor-1, só o servidor-2 responde, e não há nenhum erro:

![Desligamento elegante do servidor-1 sem nenhum erro no cliente e volta ao rodízio com o contador zerado](imagens/06-desligamento-elegante.png)

Trecho real do cenário C:

```text
16:54:08 #073 OK   servidor-1           1ms  atendimento nº 20 (python)
16:54:09 #074 ERRO Unavailable           0s  connection error: desc = "transport: Error while dialing: dial tcp ...
   ... (mais 14 erros iguais, um por segundo)
16:54:24 #089 OK   servidor-1           1ms  atendimento nº 1 (python)
16:54:28 #093 OK   servidor-2           1ms  atendimento nº 1 (python)
16:54:29 #094 OK   servidor-1           1ms  atendimento nº 5 (python)
```

![As duas réplicas derrubadas: erros Unavailable imediatos e recuperação sozinha depois do start](imagens/08-todas-fora-e-volta.png)

### 7.7 Queda no meio de um stream

Um stream fica **preso à réplica em que começou**. Se ela cai, o balanceador não pode "mudar o stream de lugar":

```bash
docker compose exec cliente cliente contagem -inicio 12   # veja de qual servidor vêm os números
docker compose kill servidor-2                            # em outro terminal, mate ESSE servidor
```

```text
16:56:07    9  (de servidor-2)
16:56:07    8  (de servidor-2)
16:56:08    7  (de servidor-2)
ERRO Unavailable: error reading from server: EOF
```

Cabe à aplicação decidir se refaz a chamada. Uma nova contagem já vai para a réplica que sobrou:

```text
16:56:46    3  (de servidor-1)
...
stream encerrado normalmente pelo servidor
```

![O stream do servidor-2 quebra com Unavailable, enquanto as chamadas unárias seguem no servidor-1](imagens/07-stream-interrompido.png)

O "What's next: Debug this Compose error with Gordon" que aparece na captura é uma dica do próprio Docker Desktop, impressa depois de comandos que terminam com erro.

Religue com `docker compose start servidor-2`.

---

## 8. Problemas comuns

Erros reais encontrados ao montar este tutorial.

### Porta 50051 recusada no Windows

**Sintoma:**

```text
Error response from daemon: ports are not available: exposing port TCP 0.0.0.0:50051 -> 127.0.0.1:0:
listen tcp 0.0.0.0:50051: bind: Foi feita uma tentativa de acesso a um soquete de uma maneira que é proibida pelas permissões de acesso.
```

**Causa:** o Hyper-V e o WSL 2 reservam blocos de portas dentro da faixa dinâmica (49152–65535), e na máquina de teste a faixa 49969–50068 estava reservada. Para ver as reservas: `netsh interface ipv4 show excludedportrange protocol=tcp`.

**Correção:** o tutorial publica as portas 15051 e 15052, fora da faixa dinâmica. Se elas também estiverem ocupadas, mude `PORTA_SERVIDOR_1` e `PORTA_SERVIDOR_2` no `.env`.

### Réplica volta, mas não recebe chamadas (descoberta por DNS)

**Sintoma:** com o cliente apontando para `dns:///servidores:50051` (o apelido de rede das duas réplicas), depois de `stop` e `start` do servidor-1 todas as chamadas continuaram indo para o servidor-2 por cerca de 30 s, e em outro teste até a próxima falha. Pior: quando o servidor-2 caiu em seguida, **todas** as chamadas falharam, mesmo com o servidor-1 de pé.

**Causa:** quando o servidor-1 caiu, o DNS do Docker parou de devolver o IP dele. O gRPC re-resolveu o nome e **tirou a réplica da lista**. Quando ela voltou, nada pediu uma nova resolução: o resolvedor DNS do gRPC **não consulta periodicamente**, só quando uma conexão falha, e respeita um intervalo mínimo de 30 s entre consultas. Diminuir esse intervalo (`dns.SetMinResolutionInterval`) não resolveu, porque o problema é que ninguém pede a consulta.

**Correção:** o resolvedor `lista` ([`cliente/main.go`](cliente/main.go)) informa as duas réplicas por nome, de forma fixa. Cada uma ganha sua própria conexão, que o gRPC fica tentando refazer, com backoff, até a réplica voltar. **Lição:** a descoberta de serviços é um problema em si. Em produção, ela fica a cargo de um registro que avisa mudanças (Consul, etcd, o Kubernetes com resolvedor `xds`) ou de um balanceador intermediário (Envoy, Linkerd).

### `docker compose run cliente` ressuscita a réplica derrubada

**Sintoma:** depois de `docker compose kill servidor-2`, um `docker compose run --rm cliente contagem` demorou cerca de 16 s e foi atendido... pelo servidor-2.

**Causa:** o serviço `cliente` tem `depends_on` com os dois servidores; o `docker compose run` **sobe as dependências** que estiverem paradas e espera ficarem saudáveis.

**Correção:** use `docker compose exec cliente cliente ...` (roda no contêiner do cliente, que já está de pé) ou `docker compose run --rm --no-deps cliente ...`.

### Falha no build ao baixar dependências

**Sintoma:** `failed to solve: process "/bin/sh -c apk add --no-cache protoc protobuf-dev && go install ..." did not complete successfully: exit code: 1` na primeira tentativa.

**Causa:** instabilidade momentânea de rede ao baixar os pacotes. A mesma etapa passou ao repetir o comando.

**Correção:** rode `docker compose up -d --build` de novo.

### Chamadas a partir de outro computador não chegam

**Causas comuns:** o firewall do sistema bloqueia as portas 15051 e 15052 (no Windows, libere-as no Windows Defender Firewall para a rede privada), os computadores estão em redes ou VLANs isoladas (redes de visitantes isolam clientes), ou o IP usado é o de outra interface (veja com `ip addr`, `ipconfig` ou `ifconfig`).

### No Windows, `-d '{"nome":"Maria"}'` dá erro de JSON

O PowerShell remove as aspas internas ao passar argumentos. Use `-d '{\"nome\":\"Maria\"}'`, ou rode o comando no Git Bash ou no WSL.

---

## 9. Limpeza

Remove os contêineres, a rede e as três imagens do tutorial (servidor, cliente e grpcurl):

```bash
docker compose --profile ferramentas down --rmi all
```

O `--profile ferramentas` inclui o serviço `grpcurl`, que só roda sob demanda; sem ele, a imagem do grpcurl não é removida. O tutorial não cria volumes.

Para remover também as imagens base usadas no build:

```bash
docker image rm python:3.12.10-slim-bookworm golang:1.24.2-alpine3.21 alpine:3.21.3
```

**Verificação:** os comandos abaixo não devem listar nada.

```bash
docker ps -a --filter name=grpc-
docker network ls --filter name=sdtr-grpc
docker images --filter reference="sdtr-grpc-*" --filter reference="fullstorydev/grpcurl"
```

Os filtros são do próprio Docker, então os comandos funcionam igual no Linux, no macOS e no PowerShell.

![Limpeza: contêineres, rede e imagens removidos e as três verificações vazias](imagens/09-limpeza.png)

Ainda sobra o **cache de build** (camadas intermediárias, centenas de MB). Ele é compartilhado com os outros projetos da máquina: o `docker builder prune` remove o cache de **todos** eles, então use-o só se souber o que está apagando.

**Reiniciar do zero:** `docker compose down && docker compose up -d --build`. Como o serviço não guarda estado, isso equivale a um ambiente novo.

---

## 10. Referências

Documentação consultada em dezembro de 2026, nas versões usadas no tutorial.

- gRPC, introdução e conceitos (RPC unária, streaming, deadlines, cancelamento): <https://grpc.io/docs/what-is-grpc/core-concepts/>
- gRPC, deadlines: <https://grpc.io/docs/guides/deadlines/>
- gRPC, códigos de status: <https://grpc.io/docs/guides/status-codes/>
- gRPC, health checking: <https://grpc.io/docs/guides/health-checking/>
- gRPC, balanceamento de carga do lado do cliente: <https://grpc.io/docs/guides/custom-load-balancing/> e <https://github.com/grpc/grpc/blob/master/doc/load-balancing.md>
- gRPC, resolução de nomes: <https://github.com/grpc/grpc/blob/master/doc/naming.md>
- gRPC, desligamento elegante: <https://grpc.io/docs/guides/server-graceful-stop/>
- Protocol Buffers, guia da linguagem proto3: <https://protobuf.dev/programming-guides/proto3/>
- grpc-go v1.72.0 (cliente Go, pacotes `balancer/roundrobin`, `resolver`, `health`): <https://pkg.go.dev/google.golang.org/grpc@v1.72.0>
- grpcio 1.71.0 (Python): <https://grpc.github.io/grpc/python/>
- grpcurl v1.9.3: <https://github.com/fullstorydev/grpcurl>
- Birrell e Nelson, *Implementing Remote Procedure Calls*, ACM TOCS, 1984: o artigo clássico que definiu o RPC.

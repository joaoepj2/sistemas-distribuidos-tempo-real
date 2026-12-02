# Roteiro de demonstração: gRPC (15 min + 5 de perguntas)

Tutorial completo: [README.md](README.md). Todos os comandos rodam na pasta `tutoriais/rpc/grpc`.

## Antes da aula (plano B preparado)

| Quando | O que fazer |
| --- | --- |
| **Na véspera** | `docker compose build` e `docker pull fullstorydev/grpcurl:v1.9.3`: imagens prontas, nada depende da rede da sala. |
| **Na véspera** | Gravar a demonstração inteira (`asciinema rec demo-grpc.cast` ou gravação de tela) para o pior caso. |
| **Na véspera** | Pedir à turma que traga o Docker funcionando e rode `docker pull fullstorydev/grpcurl:v1.9.3`. |
| **15 min antes** | `docker compose up -d` e conferir que tudo está `healthy`. Descobrir o IP da máquina (`ipconfig`, `ip addr` ou `ifconfig`) e escrevê-lo no quadro. |
| **15 min antes** | Liberar as portas 15051 e 15052 no firewall (Windows: Windows Defender Firewall, rede privada). Testar de um celular ou notebook na mesma rede. |
| **15 min antes** | Abrir 3 terminais lado a lado: **T1** logs do cliente, **T2** logs dos servidores, **T3** comandos. Fonte grande. |

Comandos dos terminais de log:

```bash
# T1
docker compose logs -f --tail 0 cliente
# T2
docker compose logs -f --tail 0 servidor-1 servidor-2
```

---

## Ato 1: Subir (3 min, de 0:00 a 3:00)

**Fala (30 s):** "Quando um serviço precisa de outro, o jeito mais natural é chamar uma função. O gRPC faz isso através da rede, entre linguagens diferentes: aqui, um cliente em Go chama um servidor em Python. Os dois foram gerados do mesmo contrato." Mostrar `proto/laboratorio.proto` (só o bloco `service`).

**T3:** o ambiente já está iniciado (a subida do zero leva cerca de 2 min, então mostro o estado):

```bash
docker compose ps --format 'table {{.Name}}\t{{.Status}}\t{{.Ports}}'
```

Esperado: `grpc-servidor-1` e `grpc-servidor-2` como `(healthy)` e `grpc-cliente` como `Up`.

**Fala:** "Esse `healthy` é uma chamada gRPC de verdade ao serviço de saúde do servidor."

**T3:** a API descoberta sem o arquivo `.proto` (reflection):

```bash
docker compose run --rm grpcurl -plaintext servidores:50051 list
```

Esperado: `grpc.health.v1.Health`, `grpc.reflection.v1alpha.ServerReflection` e `sdtr.laboratorio.v1.Laboratorio`.

---

## Ato 2: Funcionar (7 min, de 3:00 a 10:00)

### 2.1 Round robin (1 min 30)

Apontar para **T1**: as chamadas alternam `servidor-1`, `servidor-2`, `servidor-1`...

**Fala:** "O cliente tem uma conexão aberta com cada réplica e distribui as chamadas. Quem faz o balanceamento é o próprio cliente, sem um balanceador no meio."

### 2.2 A turma chama o servidor (3 min)

Quadro: o IP do apresentador. Cada colega roda no próprio notebook (no PowerShell, `-d '{\"nome\":\"SeuNome\"}'`):

```bash
docker run --rm fullstorydev/grpcurl:v1.9.3 -plaintext -d '{"nome":"SeuNome"}' \
  IP-DO-APRESENTADOR:15051 sdtr.laboratorio.v1.Laboratorio/Saudar
```

Esperado no notebook do colega:

```json
{
  "mensagem": "Olá, SeuNome! Quem responde é servidor-1.",
  "servidor": "servidor-1",
  "linguagem_servidor": "python",
  "atendimentos": "123"
}
```

Esperado em **T2**: `pedido #123: SeuNome (cliente em ?)`. O `?` aparece porque o grpcurl não preencheu o campo `linguagem_cliente`, que é opcional.

**Fala:** "Ninguém aqui tem o `.proto`: o grpcurl descobriu a API pela reflection e converteu o JSON de vocês em Protobuf."

**Plano B** (rede da sala isolada ou colegas sem Docker): o apresentador faz a chamada com o nome de 2 ou 3 colegas, usando `host.docker.internal:15051`.

### 2.3 Streaming (1 min)

```bash
docker compose exec cliente cliente contagem -inicio 5
```

Esperado: os números de 5 a 0, todos `(de servidor-N)` da **mesma** réplica, e `stream encerrado normalmente pelo servidor`.

**Fala:** "Um pedido, várias respostas pela mesma chamada. O stream inteiro fica preso a uma réplica, e isso vai importar no ato 3."

### 2.4 Deadline (1 min 30)

```bash
docker compose exec cliente cliente saudar -vezes 2 -intervalo 0s -atraso 3s -prazo 1s
```

Esperado em T3: `ERRO DeadlineExceeded 1s`. Esperado em **T2**, cerca de 2 s depois: `o cliente desistiu (deadline) antes da resposta`.

**Fala:** "Na rede, esperar para sempre não é opção. O cliente define um prazo, o prazo viaja junto com a chamada, e o servidor sabe que ninguém mais espera a resposta."

---

## Ato 3: Falhar (5 min, de 10:00 a 15:00)

Manter **T1** visível o tempo todo.

### 3.1 Desligamento elegante (1 min)

```bash
docker compose stop servidor-1
```

Esperado em **T2**: `sinal SIGTERM recebido: marcando NOT_SERVING...`. Em **T1**: **nenhum erro**, só `servidor-2`.

**Fala:** "O servidor avisou que ia sair, pelo health check, e o cliente parou de mandar chamadas para ele antes de a conexão cair."

```bash
docker compose start servidor-1
```

Esperado em T1, cerca de 5 s depois: `servidor-1` de volta, com `atendimento nº 1` (o contador estava em memória).

### 3.2 Queda no meio de um stream (1 min 30)

```bash
docker compose exec cliente cliente contagem -inicio 20
```

Ver de qual servidor vêm os números e, **enquanto conta**, matar ESSE servidor em outro terminal:

```bash
docker compose kill servidor-2      # ou servidor-1, o que estiver no stream
```

Esperado: `ERRO Unavailable: error reading from server: EOF`. Em **T1**, as chamadas unárias seguem sem erro, todas para a réplica viva.

**Fala:** "As chamadas curtas trocam de réplica, mas o stream estava no servidor que caiu e quebrou. Refazer ou não é decisão da aplicação."

### 3.3 Todas as réplicas fora (1 min 30)

```bash
docker compose kill servidor-1 servidor-2
```

Esperado em T1: `ERRO Unavailable` uma vez por segundo, **imediatamente**.

```bash
docker compose start servidor-1 servidor-2
```

Esperado em T1, em cerca de 5 s: chamadas `OK` de novo, **sem reiniciar o cliente**.

### Fechamento (1 min)

> "Uma chamada remota parece uma chamada de função, mas a rede está no meio. Por isso o gRPC tem deadline, códigos de status, health check e balanceamento no cliente. Replicar o servidor nos deu **disponibilidade**: uma réplica caiu e ninguém percebeu. Mas o RPC é **síncrono**: quando todas caíram, as chamadas falharam na hora. Uma fila guardaria a mensagem para depois; é a diferença entre **acoplamento no tempo** e **desacoplamento**."

---

## Se algo der errado

| Problema | Ação imediata |
| --- | --- |
| Algum serviço não está `healthy` | `docker compose up -d` de novo; se persistir, `docker compose down && docker compose up -d`. |
| Porta recusada na subida (Windows) | Trocar as portas no `.env` (ver README, seção 8) e subir de novo. |
| Colegas não alcançam o IP | Plano B do ato 2.2: o apresentador chama com o nome dos colegas via `host.docker.internal`. |
| Réplica derrubada voltou sozinha | Alguém usou `docker compose run cliente`, que religa as dependências: usar `docker compose exec`. |
| Nada funciona | Reproduzir a gravação feita na véspera e comentar por cima dela. |

## Depois da apresentação

```bash
docker compose --profile ferramentas down --rmi all
```

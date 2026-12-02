# Roteiro guiado: gRPC em 15 minutos

Roteiro para reproduzir o tutorial do zero, sozinho, vendo o gRPC funcionar e falhar. Cada passo traz o comando, a saída esperada e o tempo previsto. As explicações completas estão no [README.md](README.md); as capturas de tela de cada passo, em [`imagens/`](imagens/).

**Antes de começar:** Docker com Compose v2 instalado e cerca de 1 GB livre em disco. Na primeira vez, o build baixa as imagens base, então é preciso internet.

Todos os comandos rodam na pasta `tutoriais/rpc/grpc`. Abra **dois terminais** nessa pasta:

- **T1**, para acompanhar os logs;
- **T2**, para os comandos.

---

## Parte 1: Subir (3 min, de 0:00 a 3:00)

**T2:** construir e subir o ambiente. Leva cerca de 2 minutos na primeira vez e poucos segundos depois.

```bash
docker compose up -d --build
docker compose ps --format 'table {{.Name}}\t{{.Status}}\t{{.Ports}}'
```

Esperado: `grpc-servidor-1` e `grpc-servidor-2` como `(healthy)` e `grpc-cliente` como `Up` ([captura 01](imagens/01-ambiente-saudavel.png)).

O `healthy` é uma chamada gRPC de verdade ao serviço de saúde de cada servidor.

**T2:** descobrir a API sem ter o arquivo `.proto` (reflection):

```bash
docker compose run --rm grpcurl -plaintext servidores:50051 list
```

Esperado ([captura 02](imagens/02-reflection-grpcurl.png)):

```text
grpc.health.v1.Health
grpc.reflection.v1alpha.ServerReflection
sdtr.laboratorio.v1.Laboratorio
```

---

## Parte 2: Funcionar (6 min, de 3:00 a 9:00)

### 2.1 Round robin (1 min)

**T1:**

```bash
docker compose logs -f --tail 0 cliente
```

Esperado: uma linha por segundo, alternando `servidor-1` e `servidor-2` ([captura 04](imagens/04-round-robin.png)). O cliente Go mantém uma conexão com cada réplica Python e distribui as chamadas, sem balanceador no meio. **Deixe o T1 aberto até o fim.**

### 2.2 Chamada de fora do Docker (2 min)

**T2:** chamar o serviço a partir do hospedeiro, em JSON. No PowerShell, use `-d '{\"nome\":\"SeuNome\"}'`.

```bash
docker run --rm fullstorydev/grpcurl:v1.9.3 -plaintext -d '{"nome":"SeuNome"}' \
  host.docker.internal:15051 sdtr.laboratorio.v1.Laboratorio/Saudar
```

Esperado ([captura 03](imagens/03-chamada-externa.png)):

```json
{
  "mensagem": "Olá, SeuNome! Quem responde é servidor-1.",
  "servidor": "servidor-1",
  "linguagem_servidor": "python",
  "atendimentos": "19"
}
```

Troque `15051` por `15052` para falar com a outra réplica. De outra máquina da rede, use o IP do computador que roda o ambiente no lugar de `host.docker.internal`; as portas precisam estar liberadas no firewall.

No Linux, se `host.docker.internal` não resolver, acrescente `--add-host=host.docker.internal:host-gateway` ao `docker run`.

### 2.3 Streaming (1 min)

**T2:**

```bash
docker compose exec cliente cliente contagem -inicio 5
```

Esperado: os números de 5 a 0, todos `(de servidor-N)` da **mesma** réplica, e no fim `stream encerrado normalmente pelo servidor`. O stream inteiro fica preso a uma réplica, o que vai importar na parte 3.

### 2.4 Deadline (2 min)

**T2:** o cliente pede ao servidor que demore 3 s, mas só espera 1 s.

```bash
docker compose exec cliente cliente saudar -vezes 2 -intervalo 0s -atraso 3s -prazo 1s
docker compose logs --since 30s servidor-1 servidor-2 | grep desistiu
```

No PowerShell, troque `grep desistiu` por `Select-String desistiu`.

Esperado ([captura 05](imagens/05-deadline.png)):

```text
17:15:55 #001 ERRO DeadlineExceeded  1.001s  context deadline exceeded
17:15:56 #002 ERRO DeadlineExceeded      1s  context deadline exceeded
...
grpc-servidor-1  | 17:15:57 [servidor-1] pedido #45 de cliente-go: o cliente desistiu (deadline) antes da resposta
```

O prazo viajou com a chamada: o servidor soube que ninguém mais esperava a resposta.

---

## Parte 3: Falhar (6 min, de 9:00 a 15:00)

Acompanhe o **T1** durante toda esta parte.

### 3.1 Desligamento elegante (2 min)

**T2:**

```bash
docker compose stop servidor-1
```

Esperado em T1: **nenhum erro**, só `servidor-2` respondendo ([captura 06](imagens/06-desligamento-elegante.png)). Nos logs do servidor (`docker compose logs servidor-1`) aparece `sinal SIGTERM recebido: marcando NOT_SERVING...`. O servidor avisou pelo health check que ia sair, e o cliente parou de mandar chamadas para ele antes de a conexão cair.

```bash
docker compose start servidor-1
```

Esperado em T1, cerca de 5 s depois: `servidor-1` de volta ao rodízio, com `atendimento nº 1`, porque o contador estava em memória e zerou.

### 3.2 Queda no meio de um stream (2 min)

**T2:**

```bash
docker compose exec cliente cliente contagem -inicio 20
```

Veja de qual servidor vêm os números e, **enquanto a contagem corre**, derrube esse servidor num terceiro terminal (ou no T1, interrompendo os logs com Ctrl+C):

```bash
docker compose kill servidor-2      # ou servidor-1, o que estiver no stream
```

Esperado ([captura 07](imagens/07-stream-interrompido.png)):

```text
17:17:37    13  (de servidor-2)
ERRO Unavailable: error reading from server: EOF
```

As chamadas curtas trocam de réplica sozinhas, mas o stream estava na que caiu e quebrou: refazê-lo ou não é decisão da aplicação.

Religue a réplica: `docker compose start servidor-2`.

### 3.3 Todas as réplicas fora (2 min)

Com o T1 mostrando os logs do cliente (`docker compose logs -f --tail 0 cliente`), no **T2**:

```bash
docker compose kill servidor-1 servidor-2
```

Esperado em T1: `ERRO Unavailable` uma vez por segundo, **imediatamente** ([captura 08](imagens/08-todas-fora-e-volta.png)). Como o RPC é síncrono, não há onde guardar o pedido.

```bash
docker compose start servidor-1 servidor-2
```

Esperado em T1, em cerca de 5 s: chamadas `OK` de novo, alternando as réplicas, **sem reiniciar o cliente**.

---

## Conclusão

Uma chamada remota parece uma chamada de função, mas a rede está no meio. Por isso o gRPC tem deadline, códigos de status, health check e balanceamento no cliente. Replicar o servidor deu **disponibilidade**: uma réplica caiu e o cliente nem percebeu. Mas o RPC é **síncrono**: quando todas caíram, as chamadas falharam na hora. Uma fila guardaria a mensagem para depois, que é a diferença entre **acoplamento no tempo** e **desacoplamento**.

## Se algo der errado

| Problema | O que fazer |
| --- | --- |
| Algum serviço não fica `healthy` | `docker compose down && docker compose up -d --build` e ver os logs com `docker compose logs servidor-1`. |
| `ports are not available` ao subir (Windows) | As portas caíram numa faixa reservada: troque-as no `.env` (README, seção 8). |
| Uma réplica derrubada voltou sozinha | Foi usado `docker compose run cliente`, que religa as dependências: use `docker compose exec cliente cliente ...`. |
| Falha no build ao baixar pacotes | Instabilidade de rede: rode `docker compose up -d --build` de novo. |

## Ao terminar

```bash
docker compose --profile ferramentas down --rmi all
```

Detalhes e verificação da limpeza: README, [seção 9](README.md#9-limpeza) ([captura 09](imagens/09-limpeza.png)).

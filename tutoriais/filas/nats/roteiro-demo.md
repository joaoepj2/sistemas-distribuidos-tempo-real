# Roteiro de demonstração — NATS (15 minutos + 5 de perguntas)

**Responsável:** Jmzaiden16 · **Issue:** #34 · **Público:** turma de Sistemas Distribuídos e de Tempo Real.

## Preparação antes da aula (não conta nos 15 minutos)

- Abrir Docker Desktop, testar `docker compose version` e garantir imagens `nats:2.15.3` e da aplicação construídas; não depender de internet na sala.
- Na pasta deste tutorial, copiar `.env.example` para `.env`, executar `docker compose up -d` e `docker compose build publicador assinante`.
- Para demonstração B/C com sequências começando em 1, reiniciar **apenas este projeto** com `docker compose down -v` e `docker compose up -d` (isso APAGA o histórico JetStream do tutorial).
- Abrir três terminais na pasta do tutorial e deixar pronto o monitoramento `http://localhost:8224/varz`.
- Planejar participação de dois colegas para observar os assinantes A e B, respectivamente.
- Plano B: ter este roteiro e capturas dos testes guardados localmente; se necessário, mostrar logs gravados antes da aula, deixando explícito que é uma gravação.

## Ato 1 — Subir (00:00–03:00)

**00:00–01:00:** “NATS desacopla quem envia de quem recebe. Vamos comparar mensagens instantâneas com mensagens armazenadas.” Mostrar o desenho da seção 1 do README.

**01:00–02:00:** executar:

```powershell
docker compose up -d
docker compose ps
```

**Esperado:** `nats` em estado `Up`.

**02:00–03:00:** executar:

```powershell
docker compose logs --tail 15 nats
```

**Esperado:** `Starting JetStream` e `Server is ready`. Mostrar `http://localhost:8224/varz`.

## Ato 2 — Funcionar (03:00–10:00)

**03:00–06:30 — Core NATS: todos os assinantes recebem.** Em dois terminais diferentes, iniciar e esperar `Aguardando mensagens...`:

```powershell
docker compose run --rm assinante python -u assinante.py A
```

```powershell
docker compose run --rm assinante python -u assinante.py B
```

Terceiro terminal:

```powershell
docker compose run --rm publicador python -u publicador.py
```

**Esperado:** A e B recebem **5/5**, publicador envia 5/5. Pedir a dois colegas que confirmem o resultado em cada terminal. Explicar que um assinante desconectado teria perdido mensagens Core enviadas durante sua ausência.

**06:30–10:00 — JetStream: armazenamento e leitura posterior.** Executar:

```powershell
docker compose run --rm publicador python -u jetstream.py publicar
docker compose run --rm assinante python -u jetstream.py consumir
```

**Esperado:** primeiro aparecem cinco sequências publicadas; depois **5 mensagens recebidas com ACK**, apesar de o consumidor ter sido iniciado depois. Explicar *desacoplamento temporal*.

## Ato 3 — Falhar (10:00–15:00)

**10:00–11:30:** publicar mensagem de teste:

```powershell
docker compose run --rm publicador python -u falha.py publicar
```

**Esperado:** `Mensagem armazenada. Sequencia: 1` na primeira execução limpa.

**11:30–13:00:** provocar falha:

```powershell
docker compose run --rm assinante python -u falha.py falhar
```

**Esperado:** `Recebida: Mensagem que precisa ser recuperada` e `Encerrando sem enviar ACK.`. O contêiner sai com código 1 **intencionalmente**.

**13:00–14:30:** recuperar:

```powershell
docker compose run --rm assinante python -u falha.py recuperar
```

**Esperado:** a mesma mensagem reaparece e `ACK confirmado pelo servidor.`; se necessário, aguardar o prazo de ACK de 5 segundos.

**14:30–15:00 — fechamento obrigatório:** “O NATS Core demonstra comunicação desacoplada entre serviços, enquanto o JetStream acrescenta persistência e entrega pelo menos uma vez, permitindo recuperação após falha do consumidor. Por isso a aplicação precisa lidar com mensagens duplicadas.”

## Perguntas (15:00–20:00, fora do tempo de apresentação)

**NATS Core guarda mensagem?** Não por padrão. **JetStream garante execução exatamente uma vez?** Não nesse exemplo; uma mensagem pode ser reentregue. **O broker pode cair sem perda de serviço?** Não neste ambiente de um servidor; alta disponibilidade requer outra arquitetura/cluster.

## Plano B detalhado

1. Se faltar rede, usar imagens já baixadas e contêiner pré-iniciado.
2. Se a porta estiver ocupada, alterar `.env` e reiniciar o servidor.
3. Se JetStream retornar timeout por histórico já confirmado, reiniciar **só o projeto deste tutorial** com `docker compose down -v` e `docker compose up -d` antes dos experimentos B/C (não fazer isso sobre outros projetos).
4. Se Docker Desktop falhar, apresentar **capturas reais** e logs gravados previamente, declarando que não são execução ao vivo.

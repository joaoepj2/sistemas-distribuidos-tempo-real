# Roteiro de demonstração — RabbitMQ

**Duração:** 15 minutos + até 5 minutos para perguntas.

> Registre como executada somente a etapa que foi realmente testada.

## Ato 1 — Subir o ambiente (3 min)

```bash
docker compose up -d
docker compose ps
```

Mostre o contêiner ativo e o painel `http://localhost:15672`.

**Esperado:** RabbitMQ em execução e painel acessível.

## Ato 2 — Fluxo normal (7 min)

Terminal 1:
```bash
python consumidor.py
```

Terminal 2:
```bash
python produtor.py
```

Digite uma mensagem e mostre-a chegando ao consumidor. Convide alguém a sugerir o conteúdo.

**Conceito:** o broker intermedeia a comunicação entre processos independentes.

## Ato 3 — Falha do consumidor (5 min)

1. Pare o consumidor com `CTRL+C`.
2. Envie duas mensagens pelo produtor.
3. No painel, mostre as mensagens em **Ready**.
4. Execute novamente `python consumidor.py`.
5. Mostre as mensagens sendo recebidas.

**Conceito:** as mensagens aguardam na fila enquanto o consumidor está indisponível.

## Plano B

Se o painel não abrir, confira `docker compose ps` e `docker compose logs rabbitmq`. Se a imagem não estiver baixada, execute `docker compose pull` antes da apresentação. Use capturas de tela apenas se forem registros de testes realmente realizados.

## Encerramento

O RabbitMQ permite comunicação assíncrona e desacoplamento temporal. Esta demonstração cobre falha de consumidor, mas não cluster ou replicação de brokers.

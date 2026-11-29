# Roteiro de demonstração — RabbitMQ (15 minutos + 5 de perguntas)

**Responsável:** José Cleber · **Issue:** #32 · **Pré-requisito:** imagens Docker já baixadas e aplicativos Python já construídos (`docker compose build produtor consumidor`). Preferir começar com broker `healthy`; em caso de demora, usar a janela de logs já aberta. **Todos os terminais devem estar na pasta com este `docker-compose.yml`** e a fila `tarefas` deve estar vazia no início.

| Tempo | Ação | Comando / painel | Evidência esperada |
|---|---|---|---|
| 0:00–3:00 | Subir e verificar | `docker compose up -d`; `docker compose ps`; `docker compose exec rabbitmq rabbitmq-diagnostics -q ping` | `healthy`, `Ping succeeded` |
| 3:00–5:00 | Produtor sem consumidor | `docker compose run --rm produtor` | 5 mensagens em `tarefas`, `Ready: 5` |
| 5:00–7:00 | Consumidor e ACK | `docker compose run --rm consumidor` | 5 ACKs, `Ready: 0` |
| 7:00–9:00 | Roteamento Direct | `docker compose run --rm produtor python -u roteamento.py direct` | Filas `erros:2`, `informacoes:1` |
| 9:00–10:00 | Roteamento Topic | `docker compose run --rm produtor python -u roteamento.py topic` | Filas `pedidos:2`, `pagamentos:2` |
| 10:00–15:00 | Falha e recuperação | Publicar; iniciar consumidor com falha; `docker kill`; iniciar consumidor normal | `Unacked:1` → 5 prontas → 5 ACKs |

**Para fazer a demonstração de falha:**

Terminal A (publicar):
```bash
docker compose run --rm produtor
```

Terminal B (consumidor com falha):
```bash
docker compose run --rm --name rabbitmq-tutorial-falha -e SIMULAR_FALHA=1 consumidor
```

Terminal C (interromper enquanto B aguarda):
```bash
docker kill rabbitmq-tutorial-falha
```

Terminal C (recuperação):
```bash
docker compose run --rm consumidor
```

> Evite consumir mensagens com consumidores antigos ainda em execução. A pausa de simulação pode levar a timeout de heartbeat; execute `docker kill` logo após a mensagem `[FALHA]`, idealmente em menos de 20 segundos.

**Participação da turma:** peça a um colega para abrir `Queues and Streams`, identificar `Ready` e `Unacked` e explicar o que muda após a falha. Outro colega pode acompanhar o comando de recuperação no terminal.

**Fechamento obrigatório:** “O RabbitMQ desacopla produtores de consumidores e usa confirmações para reentregar mensagens quando um consumidor cai. Isso melhora a tolerância a falhas do processamento, mas não substitui a redundância do próprio broker e pode exigir tratamento de mensagens duplicadas.”

## Plano B

1. Antes da aula, baixe a imagem RabbitMQ e construa as imagens Python; abra três terminais na pasta correta.
2. Mantenha o broker inicializado e saudável, caso a internet ou subida do ambiente demore.
3. Capture prints das filas `tarefas` com `Ready=5`, `Unacked=1`, `Ready=0`, e dos roteamentos `direct` e `topic`.
4. Grave previamente um vídeo/terminal da sequência para mostrar somente se a demonstração ao vivo falhar.
5. Se a porta padrão estiver ocupada, altere as portas em `.env` e explique o novo endereço local.

## Perguntas prováveis (5 minutos)

- **Por que usar uma fila?** Desacoplar a produção e o processamento no tempo.
- **O que muda entre Direct e Topic?** Chave exata versus padrão de palavras.
- **Por que usamos ACK manual?** Para permitir reentrega quando o consumidor cai antes de confirmar.
- **Existe processamento exatamente uma vez?** Não neste exemplo; uma tarefa pode ser reentregue, e a aplicação deve tolerar duplicação.
- **Se o RabbitMQ cair?** Este laboratório não tem cluster de brokers nem failover do broker; o volume persistente não é redundância.

## Preparação rápida antes de entrar em sala

```bash
docker compose config --quiet
docker compose up -d
docker compose build produtor consumidor
docker compose ps
```

O arquivo `.env` deve ter sido criado a partir de `.env.example`. Se a fila `tarefas` não estiver vazia por testes anteriores, esvazie-a pelo painel **somente em ambiente de laboratório**, depois de salvar as evidências, ou reinicie o laboratório com `docker compose down -v` **apenas se estiver autorizado a apagar os dados**. Se `WEB_PORT` for alterada, abra o endereço correspondente; não copie indiscriminadamente URLs com `15673`.

## Revisão obrigatória antes da apresentação

Peça que outro aluno use uma cópia limpa dos arquivos e documente a data, o sistema operacional, os comandos, as divergências e correções. Registre os commits semanais e abra o Pull Request somente após essa revisão.

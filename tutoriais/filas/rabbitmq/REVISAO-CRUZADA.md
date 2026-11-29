# Revisão cruzada — RabbitMQ

> **Pendente.** Preencher somente após executar os testes em máquina limpa. Não inventar resultados.

- **Aluno revisor:**
- **Data e hora:**
- **SO / arquitetura:**
- **Versão Docker / Compose:**
- **Matrícula ou turma (se exigida):**
- **Commit ou branch testada:**
- **Portas escolhidas no `.env`:**

## Preparação

- [ ] Baixei/cliquei na branch correta e abri a pasta `tutoriais/filas/rabbitmq/`.
- [ ] Copiei `.env.example` para `.env`.
- [ ] `docker compose config --quiet` terminou sem erro.
- [ ] `docker compose up -d` iniciou o broker; `docker compose ps` indicou `healthy`.
- [ ] `docker compose exec rabbitmq rabbitmq-diagnostics -q ping` mostrou `Ping succeeded`.
- [ ] `docker compose build produtor consumidor` completou sem erro.

## Experimentos

- [ ] Produtor publicou cinco mensagens e a fila mostrou `Ready: 5` sem consumidor ativo.
- [ ] Consumidor confirmou cinco mensagens e a fila `tarefas` terminou em zero.
- [ ] Dois consumidores independentes receberam, juntos, as cinco tarefas.
- [ ] Direct mostrou duas mensagens em `lab.direct.erros` e uma em `lab.direct.informacoes`.
- [ ] Topic mostrou duas mensagens em `lab.topic.pedidos` e duas em `lab.topic.pagamentos`.
- [ ] Consumidor simulado recebeu uma tarefa sem ACK (`Unacked: 1`).
- [ ] Após `docker kill`, a tarefa voltou a ficar disponível e foi confirmada pelo consumidor normal.
- [ ] `docker compose down` removeu contêiner/rede do laboratório sem afetar outros projetos.
- [ ] Se autorizado e sem evidências a preservar, `docker compose down -v` limpou o volume para reinício do zero.

## Relato

**Comandos executados, saídas verificadas, prints/logs:**


**Erros ou instruções confusas encontrados:**


**Correções realizadas pelo autor e commit correspondente:**


**Resultado da revisão:** [ ] Aprovado  [ ] Necessita correções

**Assinatura ou link do comentário do revisor no Pull Request:**

# Revisão cruzada — execução independente

**Tutorial:** NATS / Issue #34 / Jmzaiden16

**Revisor(a):** ____________________  **GitHub:** ____________________  **Data:** __________

A revisão **ainda não foi realizada**. O revisor deve baixar ou clonar o tutorial sem usar o volume da máquina do autor.

## Checklist do revisor

- [ ] Li o README sem orientação oral do autor.
- [ ] `docker compose config --quiet` passou.
- [ ] `docker compose up -d` iniciou NATS e logs indicaram `Server is ready`.
- [ ] `docker compose build publicador assinante` concluiu.
- [ ] Assinantes A e B receberam 5/5 notificações cada.
- [ ] JetStream publicou antes de consumir e recuperou 5/5 com ACK.
- [ ] Teste de falha retornou código 1 proposital e recuperação recebeu mesma mensagem com ACK.
- [ ] Entendi a diferença entre NATS Core e JetStream.
- [ ] Consegui realizar a limpeza e apagar apenas o volume deste tutorial.
- [ ] O roteiro cabe em 15 minutos e tem plano B.

**Dificuldades e erros encontrados:**

____________________________________________________

**Sugestões de correção:**

____________________________________________________

**Correções aplicadas pelo autor (preencher depois):**

____________________________________________________

**URL do comentário da revisão no Pull Request:** _______________________________

**Observação:** não marcar itens antecipadamente. O professor solicita execução independente real e comentário na revisão do PR.

## Resultado da revisão cruzada

- **Revisor:** José Cleber
- **GitHub:** @Josecleber
- **Data:** 29/11/2026
- **Pull Request:** https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/pull/35
- **Resultado:** APROVADO

O revisor registrou a verificação da documentação e dos experimentos de Publish/Subscribe, JetStream e recuperação após falha.

Segundo o parecer publicado, os testes realizados funcionaram conforme esperado e não foram identificados problemas que impeçam a reprodução do tutorial.

A aprovação também foi registrada formalmente no GitHub.

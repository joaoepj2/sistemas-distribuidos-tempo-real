# Revisão cruzada — Nginx

**Tutorial:** @PedroHen2004 | **Issue:** #67

Este documento deve ser preenchido **somente após execução real por outro aluno**.

| Item | Resultado observado |
| --- | --- |
| Docker Compose inicia 3 contêineres | PENDENTE |
| Balanceamento: respostas de A e B | PENDENTE |
| Falha de A: respostas somente do B | PENDENTE |
| Recuperação de A: volta a responder | PENDENTE |
| README reproduzível sem ajuda | PENDENTE |

**Revisor:** PENDENTE  
**Conta GitHub:** PENDENTE  
**Data:** PENDENTE  
**Link do comentário no PR:** PENDENTE  
**Parecer final:** PENDENTE

Não declarar aprovação antecipadamente. Registrar problemas e correções encontrados.

## Revisão cruzada concluída — 02/12/2026

**Revisor:** José Cleber (@Josecleber)
**Responsável:** PedroHen2004
**Pull Request:** https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/pull/69
**Resultado:** APROVADO

Foram verificados o funcionamento dos três contêineres,
o balanceamento Round Robin, a continuidade do serviço
com o servidor A parado e a recuperação após o reinício.

O teste automatizado concluiu com a mensagem:
[APROVADO] Balanceamento, falha e recuperacao validados.

O parecer e a aprovação foram registrados no PR #69
pela conta Josecleber.

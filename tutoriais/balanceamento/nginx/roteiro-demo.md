# Roteiro de demonstração — 15 minutos

**Responsável:** @PedroHen2004 | **Issue:** #67

1. **0–2 min | Problema:** indisponibilidade de servidor e picos de acesso.
2. **2–4 min | Arquitetura:** cliente -> Nginx -> dois backends Docker; explicar round robin.
3. **4–6 min | Preparação:** mostrar `docker compose ps` e `docker compose exec -T balanceador nginx -t`.
4. **6–9 min | Balanceamento:** executar 10 requisições e explicar alternância A/B.
5. **9–12 min | Falha:** parar `web-a`, executar seis requisições, observar B.
6. **12–14 min | Recuperação:** iniciar A, aguardar sete segundos e demonstrar A/B.
7. **14–15 min | Conclusão:** explicar health check passivo e que Nginx continua ponto único de falha.

**Perguntas prováveis:**
- Por que apenas o Nginx publica porta? Para os backends ficarem isolados.
- Qual algoritmo é usado? Round Robin padrão.
- O Nginx realiza checagem ativa? Não nesta configuração: checagem passiva.
- Isto é alta disponibilidade integral? Não; garante continuidade após falha de um backend, mas não redundância do balanceador.

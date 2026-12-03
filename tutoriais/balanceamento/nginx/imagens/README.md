# Evidências reais (adicionar depois dos testes)

Salvar **capturas de tela reais** com estes nomes:

1. `01-containers.png` — `docker compose ps` mostrando três contêineres.
2. `02-balanceamento.png` — respostas alternadas A e B.
3. `03-falha-web-a.png` — `docker compose stop web-a` e requisições atendidas por B.
4. `04-recuperacao.png` — A e B após `docker compose start web-a`.
5. `05-nginx-validado.png` — saída de `nginx -t` e aprovação do teste automático.

Não produzir evidências fictícias. Imagens só devem entrar no PR depois da execução verdadeira.

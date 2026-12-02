# Roteiro da demonstração: HAProxy (15 min + 5 de perguntas)

Tutorial completo: [README.md](README.md)

## Antes da aula (checklist)

- [ ] `docker compose pull` executado em casa (não depender da rede da sala)
- [ ] `cp .env.example .env` feito na pasta `tutoriais/balanceamento/haproxy`
- [ ] Ensaio completo com `docker compose down -v && docker compose up -d --wait`
- [ ] Ambiente **já iniciado** em uma segunda janela (Plano B do Ato 1)
- [ ] Gravação de tela da demonstração inteira (OBS ou `asciinema rec`) pronta para o pior caso
- [ ] IP do notebook na rede da sala anotado no quadro (`ip -4 addr` / `ipconfig`)
- [ ] Dois terminais abertos em `tutoriais/balanceamento/haproxy`: **T1** (comandos) e **T2** (`demo/testar-carga.sh`), além do navegador aberto em `http://localhost:8404/stats` (logado com `admin` / `sdtr-lab-2026`)
- [ ] Fonte do terminal e zoom do navegador grandes o suficiente para a sala ler

---

## Ato 1: Subir (3 min), de 0:00 a 3:00

| Tempo | Fala / ação | Comando (T1) | Saída esperada |
| --- | --- | --- | --- |
| 0:00 | "Se uma aplicação roda em um único servidor e ele cai, todo mundo fica fora. Hoje vamos ver como o HAProxy distribui carga e isola falhas." | *(mostrar o diagrama do README)* | |
| 0:45 | Subir os 4 contêineres (1 HAProxy + 3 backends) | `docker compose up -d --wait` | 4 contêineres `Healthy` em ~12 s |
| 1:45 | Conferir saúde e portas expostas | `docker compose ps` | `sdtr-haproxy` (`8080`, `8404`) e `web1`–`web3` `(healthy)` |
| 2:15 | Mostrar o painel `/stats` no navegador | Abrir `http://localhost:8404/stats` | `web1`, `web2`, `web3` em verde (`UP`, `L7OK`) |

**Plano B do Ato 1:** se a subida demorar ou houver qualquer erro de rede/Docker, troque para o ambiente pré-iniciado e mostre `docker compose ps` + o painel `/stats`.

---

## Ato 2: Funcionar (7 min), de 3:00 a 10:00

| Tempo | Fala / ação | Comando (T1) | Saída esperada |
| --- | --- | --- | --- |
| 3:00 | Enviar 6 requisições em sequência e mostrar o `roundrobin` | `for i in 1 2 3 4 5 6; do curl -sS http://localhost:8080; done` | Alterna `web1 → web2 → web3 → web1 → web2 → web3` |
| 4:30 | Mostrar no painel `/stats` que os contadores de sessões (`Total`) subiram de forma igual nos 3 nós | *(alternar para o navegador)* | Contadores equilibrados entre `web1`, `web2` e `web3` |
| 5:30 | **Turma participa:** pedir para colegas acessarem `http://<IP-DO-NOTEBOOK>:8080` pelo navegador/celular ou `curl` e recarregarem a página | No notebook do colega: `curl http://<IP>:8080` | Cada colega vê o nome do servidor mudando; contadores sobem ao vivo no `/stats` |
| 8:30 | Mostrar o log HTTP do HAProxy comprovando qual backend atendeu cada IP da turma | `docker compose logs --tail=15 haproxy` | Linhas com IP de origem, `web_backends/web1`, `web2`, `web3` e status `200` |

**Plano B da participação:** se o Wi-Fi da sala tiver *client isolation* (bloqueando acesso entre notebooks), peça a um colega que dite quantas requisições disparar e rode `seq 1 12 | xargs -I{} curl -sS http://localhost:8080` ao vivo.

---

## Ato 3: Falhar (5 min), de 10:00 a 15:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 10:00 | Iniciar o cliente contínuo (1 req/s) | **T2:** `sh demo/testar-carga.sh` | `#001 web1 [HTTP 200]`, `#002 web2`, `#003 web3`... |
| 10:20 | **Falha 1 — derrubar `web1`** | **T1:** `docker compose stop web1` | Em ~5 s, `web1` fica vermelho (`DOWN` / `L4TOUT`) no `/stats` |
| 11:00 | Apontar para o T2: "nenhum cliente recebeu erro (`redispatch`), o tráfego agora divide só entre `web2` e `web3`" | *(olhar T2 e `/stats`)* | Apenas `web2` e `web3` respondendo `[HTTP 200]` |
| 11:45 | **Recuperação do `web1`** | **T1:** `docker compose start web1` | Após ~4 s (`rise 2`), `web1` volta a ficar verde (`UP`) e reentra no rodízio |
| 12:30 | **Falha 2 — falha de aplicação (L7) sem derrubar o contêiner** | **T1:** `docker compose exec web2 mv /usr/share/nginx/html/health.txt /usr/share/nginx/html/health.txt.bak` | `web2` continua rodando, mas `/health` retorna `503` → `/stats` marca `DOWN` (`L7STS`) |
| 13:30 | Restaurar `/health` do `web2` | **T1:** `docker compose exec web2 mv /usr/share/nginx/html/health.txt.bak /usr/share/nginx/html/health.txt` | Em ~4 s, `web2` volta para `UP` (`L7OK`) |
| 14:15 | **Fechamento obrigatório** (dizer em voz alta) | `Ctrl+C` no T2 | |

**Fechamento obrigatório:**

> "Balancear carga não serve apenas para dividir trabalho entre máquinas: combinado com *health checks* ativos e *redispatch*, ele desacopla o cliente de servidores individuais e transforma a falha de um nó em um evento transparente, garantindo **disponibilidade** e **tolerância a falhas**."

**Plano B do Ato 3:** se o painel `/stats` demorar a atualizar no navegador, force `F5` ou rode `curl -sS -u admin:sdtr-lab-2026 "http://localhost:8404/stats;csv" | grep "^web_backends" | cut -d',' -f1,2,18,37` no terminal; no pior caso, exiba a gravação de tela preparada.

---

## Perguntas prováveis (5 min)

| Pergunta | Resposta curta |
| --- | --- |
| E se o próprio HAProxy cair? | Ele vira ponto único de falha. Em produção, sobem-se dois HAProxies com **Keepalived (VRRP)** compartilhando um IP virtual. |
| Qual a diferença para o NGINX Open Source? | O NGINX Open Source só tem health check **passivo** (descobre a falha quando um cliente toma erro). Health check ativo e dashboard só existem no NGINX Plus (pago). |
| Por que usar `fall 3` e `rise 2` em vez de `1`? | Para evitar *flapping* (tirar e recolocar um servidor por causa de uma única oscilação momentânea de rede). |
| O que acontece com sessões de login? | Se a sessão ficar na RAM do backend, o usuário perde o login ao trocar de nó. A solução é guardar sessões fora (ex.: Redis) ou usar *sticky sessions* (cookies). |

## Depois da aula

```bash
docker compose down -v
```

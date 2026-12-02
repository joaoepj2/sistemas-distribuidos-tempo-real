# HAProxy: balanceamento de carga HTTP e failover com health checks ativos

Tutorial da disciplina de Sistemas Distribuídos e de Tempo Real. Reserva do tema: [issue #43](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/issues/43).

| | |
| --- | --- |
| **Software** | HAProxy 3.0.8 (`haproxy:3.0.8-alpine`) + 3 backends NGINX 1.27.4 (`nginx:1.27.4-alpine`) |
| **Problema distribuído** | Distribuição de tráfego entre múltiplos servidores e remoção automática de nós com falha |
| **Nós** | 1 balanceador HAProxy + 3 servidores backend (`web1`, `web2`, `web3`) — 4 contêineres |
| **Tempo de demonstração** | 15 minutos ([roteiro-demo.md](roteiro-demo.md)) |
| **Testado em** | 02/12/2026, Ubuntu 24.04 com Docker Engine 29.1.3 e Compose v2.40.3: 4 contêineres saudáveis, `roundrobin`, falha de contêiner (`L4TOUT`) e falha HTTP (`L7STS`) verificados |
| **Autor** | Paulo Ricardo ([@PauloRicardo03](https://github.com/PauloRicardo03)) |

---

## 1. Visão geral

### Que problema o HAProxy resolve

Quando uma aplicação web roda em **um único servidor**, dois problemas clássicos de sistemas distribuídos aparecem:

1. **Limite de escala:** o servidor tem um teto fixo de CPU, memória e conexões simultâneas.
2. **Ponto único de falha (SPOF):** se o processo travar ou a máquina cair, todo o serviço fica indisponível para os usuários.

Um **balanceador de carga** (*load balancer*) como o **HAProxy** fica na frente de um grupo (*pool*) de servidores idênticos e recebe todas as requisições dos clientes. Ele decide para qual servidor enviar cada pedido e monitora continuamente a saúde de cada nó por meio de **health checks ativos**. Quando um servidor para de responder ou começa a retornar erros no endpoint `/health`, o HAProxy o retira automaticamente da rotação e redireciona o tráfego para os nós saudáveis — sem que o cliente precise saber o endereço individual de cada servidor.

### Arquitetura da demonstração

```mermaid
flowchart LR
    C[Clientes<br/>navegador / curl / turma] --> F[Frontend HTTP<br/>HAProxy :8080]
    A[Admin / Projeção<br/>navegador] --> S[Painel /stats<br/>HAProxy :8404]

    subgraph LB [HAProxy - Camada 7]
        F --> B[Backend web_backends<br/>balance roundrobin<br/>GET /health a cada 2s]
        S -. monitora .-> B
    end

    subgraph Pool [Servidores Backend - rede sdtr-haproxy]
        W1[web1<br/>NGINX :8080]
        W2[web2<br/>NGINX :8080]
        W3[web3<br/>NGINX :8080]
    end

    B -- tráfego + health check --> W1
    B -- tráfego + health check --> W2
    B -- tráfego + health check --> W3
```

### Alternativas e quando não usar

| Opção | Quando faz sentido | Diferença principal em relação ao HAProxy |
| --- | --- | --- |
| **HAProxy** *(este tutorial)* | Balanceamento TCP/HTTP de alta performance com observabilidade pronta | Traz **health checks ativos** e **painel `/stats`** nativos e gratuitos na versão Open Source |
| **NGINX (Open Source)** | Servidor de arquivos estáticos + proxy reverso simples | Na versão Open Source, o health check é apenas **passivo** (`max_fails`/`fail_timeout`): só descobre a falha quando um cliente real sofre erro. Health check ativo e dashboard são pagos (NGINX Plus) |
| **Envoy** | Ambientes *cloud-native* e *service mesh* (Istio) com configuração dinâmica via API | Configuração mais verbosa; brilha quando gerenciado por um plano de controle |
| **DNS Round-Robin** | Distribuição básica sem proxy intermediário | Não faz health check nem remove rapidamente nós caídos por causa do cache (TTL) nos clientes |

**Quando não usar o HAProxy:**
- Se você precisa de um servidor web para servir arquivos estáticos diretamente (o HAProxy é apenas proxy/balanceador, não serve arquivos do disco como o NGINX).
- Se a sua aplicação guarda **estado em memória local** (como sessões não compartilhadas) sem estratégia de *sticky sessions* ou armazenamento externo (ex.: Redis): o usuário alternaria de servidor a cada clique e perderia a sessão.
- **Atenção ao próprio balanceador:** um único HAProxy elimina o SPOF dos backends, mas ele próprio pode se tornar ponto único de falha. Em produção, usam-se dois HAProxies com **Keepalived (VRRP)** compartilhando um IP virtual.

---

## 2. Conceitos mínimos

| Termo | Significado |
| --- | --- |
| **Frontend** | Ponto de entrada do HAProxy: define em qual IP/porta ele escuta os clientes e para qual `backend` encaminhar o tráfego |
| **Backend** | Conjunto (*pool*) de servidores reais que processam as requisições, junto com o algoritmo de balanceamento e as regras de *health check* |
| **Round-Robin** | Algoritmo de balanceamento que distribui as requisições em rodízio igualitário entre os servidores saudáveis (`web1 → web2 → web3 → web1`) |
| **Balanceamento L4 vs. L7** | **L4 (TCP)** encaminha pacotes olhando apenas IP e porta; **L7 (HTTP)** inspeciona URL, cabeçalhos e códigos HTTP (como `200` ou `503`) |
| **Health check ativo** | Sondagem periódica enviada pelo próprio balanceador (ex.: `GET /health` a cada 2 s) independentemente do tráfego dos clientes |
| **Threshold (`fall` / `rise`)** | Quantidade de falhas seguidas (`fall`) para declarar um nó `DOWN` e de sucessos seguidos (`rise`) para trazê-lo de volta a `UP` |
| **Redispatch** | Diretiva que instrui o HAProxy a reenviar automaticamente uma requisição para outro backend saudável caso o escolhido falhe durante a conexão |
| **Painel `/stats`** | Interface web embutida no HAProxy que exibe em tempo real o estado (`UP`/`DOWN`), o motivo do último check (`L7OK`, `L7STS`, `L4TOUT`) e contadores de requisições |

---

## 3. Pré-requisitos

| Item | Requisito |
| --- | --- |
| Sistema operacional | Linux (referência — testado no Ubuntu 24.04), Windows 10/11 com WSL2 ou macOS |
| Docker | Docker Engine 24+ ou Docker Desktop, com Compose v2 (`docker compose version`) |
| Utilitários | `curl` e navegador web para abrir o painel `/stats` |
| Memória | Cerca de **55 MiB** no total para os 4 contêineres (~15 MiB para o HAProxy e ~13 MiB para cada backend NGINX) |
| Disco | Cerca de **110 MB** para as duas imagens Alpine (`haproxy:3.0.8-alpine` e `nginx:1.27.4-alpine`) |
| Rede | Internet apenas na primeira execução para baixar as imagens |

### Portas expostas

Todas usam portas altas para evitar conflito com serviços locais (como Apache/NGINX na porta 80) e eliminar a necessidade de privilégios de `root`:

| Contêiner | Porta na sua máquina | Porta no contêiner | Função |
| --- | --- | --- | --- |
| `sdtr-haproxy` | `8080` | `8080` | Entrada HTTP balanceada para os clientes |
| `sdtr-haproxy` | `8404` | `8404` | Painel de estatísticas em tempo real (`/stats`) |
| `sdtr-web1`, `web2`, `web3` | *(não expostas)* | `8080` | Acessíveis apenas pela rede interna Docker `sdtr-haproxy` |

---

## 4. Instalação

### Estrutura da pasta

```text
tutoriais/balanceamento/haproxy/
├── README.md               # este tutorial
├── docker-compose.yml      # HAProxy + 3 backends + rede dedicada + volumes nomeados
├── .env.example            # versões fixas das imagens, portas e senha do /stats
├── roteiro-demo.md         # roteiro de 15 minutos com tempos e Plano B
├── haproxy/
│   └── haproxy.cfg         # configuração comentada do HAProxy
├── backend/
│   ├── default.conf        # configuração NGINX dos backends (/ e /health)
│   └── entrypoint.sh       # gera os arquivos de identificação e saúde no volume
├── demo/
│   └── testar-carga.sh     # cliente em loop que envia 1 requisição/segundo
└── imagens/                # capturas de tela da execução
```

### Passo a passo

1. Entre na pasta do tutorial e crie o arquivo `.env` a partir do modelo versionado:

```bash
cd tutoriais/balanceamento/haproxy
cp .env.example .env
```

No PowerShell (Windows), use `Copy-Item .env.example .env`.

2. Suba todo o ambiente com um único comando e aguarde os *health checks* ficarem saudáveis:

```bash
docker compose up -d --wait
```

3. Verifique que os 4 contêineres estão de pé e saudáveis:

```bash
docker compose ps
```

Saída esperada:

```text
NAME           IMAGE                  SERVICE   STATUS                    PORTS
sdtr-haproxy   haproxy:3.0.8-alpine   haproxy   Up 24 seconds (healthy)   0.0.0.0:8080->8080/tcp, 0.0.0.0:8404->8404/tcp
sdtr-web1      nginx:1.27.4-alpine    web1      Up 30 seconds (healthy)   80/tcp
sdtr-web2      nginx:1.27.4-alpine    web2      Up 30 seconds (healthy)   80/tcp
sdtr-web3      nginx:1.27.4-alpine    web3      Up 30 seconds (healthy)   80/tcp
```

---

## 5. Configuração

Todos os arquivos de configuração estão comentados linha a linha no repositório. Abaixo estão os trechos essenciais e o **porquê** de cada escolha.

### `.env.example` — versões fixas e credenciais de laboratório

Fixamos `HAPROXY_IMAGE=haproxy:3.0.8-alpine` e `NGINX_IMAGE=nginx:1.27.4-alpine` para garantir reprodutibilidade (nunca `latest`). As portas (`8080` e `8404`) e as credenciais do painel `/stats` (`admin` / `sdtr-lab-2026`) podem ser ajustadas no `.env` local sem editar o Compose.

### `haproxy/haproxy.cfg` — balanceamento, health check e DNS dinâmico

Os blocos mais importantes do arquivo [haproxy/haproxy.cfg](haproxy/haproxy.cfg):

- **`defaults` com `option redispatch` e `retries 2`:** garante que, se um cliente cair exatamente no intervalo entre um backend morrer e o health check marcá-lo `DOWN`, o HAProxy tenta outro nó saudável antes de devolver erro ao usuário.
- **`resolvers docker_dns` (`127.0.0.11:53`):** resolve um problema clássico de HAProxy no Docker. Sem esse bloco, o HAProxy só consulta o DNS na inicialização; se um contêiner reiniciar e mudar de IP, o HAProxy continuaria mandando tráfego para o IP antigo.
- **`backend web_backends`:**
  ```haproxy
  backend web_backends
      balance roundrobin
      option httpchk
      http-check send meth GET uri /health ver HTTP/1.1 hdr Host localhost
      http-check expect status 200
      default-server inter 2s fastinter 1s fall 3 rise 2 resolvers docker_dns init-addr last,libc,none
      server web1 web1:8080 check
      server web2 web2:8080 check
      server web3 web3:8080 check
  ```
  - `option httpchk` + `http-check expect status 200`: faz uma checagem **na Camada 7 (HTTP)**. Não basta a porta TCP estar aberta; o backend precisa responder `200 OK` em `/health`.
  - `inter 2s fastinter 1s fall 3 rise 2`: checa a cada 2 s quando está saudável, acelera para 1 s durante uma transição, marca `DOWN` após 3 falhas seguidas e retorna para `UP` após 2 sucessos seguidos.
- **`frontend stats_front` (`:8404/stats`):** ativa o dashboard web protegido por senha (`stats auth "$STATS_USER:$STATS_PASS"`) e com atualização automática a cada 5 s.

### `backend/default.conf` e `backend/entrypoint.sh`

Cada backend NGINX escuta na porta `8080` e expõe apenas dois caminhos:
- `/` → devolve `Servidor: webX (hostname=...)` com `Cache-Control: no-store` (assim o navegador não esconde o balanceamento no cache).
- `/health` → devolve `200 OK` enquanto o arquivo `/usr/share/nginx/html/health.txt` existir no volume nomeado; se o arquivo for removido, devolve **HTTP 503**, permitindo simular uma falha de aplicação com o contêiner ainda ligado.

---

## 6. Demonstração

O roteiro cronometrado de 15 minutos, com falas, comandos e Plano B, está em [roteiro-demo.md](roteiro-demo.md).

Resumo do fluxo normal:

1. **Testar o rodízio (`roundrobin`) via terminal:**

```bash
for i in 1 2 3 4 5 6; do curl -sS http://localhost:8080; done
```

Saída esperada (alternando entre os 3 backends):

```text
Servidor: web1 (hostname=7cf08afd3c13)
Servidor: web2 (hostname=76ce9253337a)
Servidor: web3 (hostname=bd2139a37aab)
Servidor: web1 (hostname=7cf08afd3c13)
Servidor: web2 (hostname=76ce9253337a)
Servidor: web3 (hostname=bd2139a37aab)
```

2. **Abrir o painel de estatísticas no navegador:** acesse `http://localhost:8404/stats` (usuário `admin`, senha `sdtr-lab-2026`). Os três servidores `web1`, `web2` e `web3` aparecem em verde (`UP`), com status `L7OK` e contadores de requisições equilibrados.

![Painel stats do HAProxy com web1, web2 e web3 saudáveis](imagens/01-painel-stats-saudavel.jpg)

3. **Participação da turma:** colegas na mesma rede acessam `http://<IP-DO-NOTEBOOK>:8080` pelo navegador ou celular (dando F5) e veem suas requisições sendo atendidas por servidores diferentes, enquanto o contador de sessões sobe ao vivo no painel `/stats`.

---

## 7. Verificação e teste de falhas

Antes de provocar falhas, abra um segundo terminal e inicie o cliente contínuo (1 requisição por segundo):

```bash
sh demo/testar-carga.sh
```

Saída esperada em operação normal:

```text
[14:35:20] #001 -> Servidor: web1 (hostname=7cf08afd3c13) [HTTP 200]
[14:35:21] #002 -> Servidor: web2 (hostname=76ce9253337a) [HTTP 200]
[14:35:22] #003 -> Servidor: web3 (hostname=bd2139a37aab) [HTTP 200]
```

### Teste de falha 1: queda abrupta de um contêiner (`L4TOUT`)

1. Derrube `web1`:

```bash
docker compose stop web1
```

2. Aguarde cerca de 6 segundos e consulte o estado via CSV do painel `/stats`:

```bash
curl -sS -u admin:sdtr-lab-2026 "http://localhost:8404/stats;csv" \
  | grep "^web_backends" | cut -d',' -f1,2,18,37
```

Saída esperada:

```text
web_backends,web1,DOWN,L4TOUT
web_backends,web2,UP,L7OK
web_backends,web3,UP,L7OK
web_backends,BACKEND,UP,
```

Observe no terminal do `testar-carga.sh`: **nenhuma requisição devolve erro** (graças ao `option redispatch`) e todo o tráfego passa a alternar apenas entre `web2` e `web3`.

![Painel stats mostrando web1 marcado como DOWN (L4TOUT) após parar o contêiner](imagens/02-falha-web1-l4tout.jpg)

3. Religue `web1` e aguarde ~4 segundos:

```bash
docker compose start web1
```

Após 2 checagens bem-sucedidas (`rise 2`), `web1` volta automaticamente para `UP` (`L7OK`) e reentra no rodízio.

### Teste de falha 2: falha na aplicação com o servidor ligado (`L7STS`)

Este teste mostra a vantagem do **health check ativo na Camada 7 (HTTP)** sobre um teste apenas TCP: o contêiner `web2` continua rodando com a porta aberta, mas seu endpoint `/health` passa a devolver `HTTP 503`.

1. Simule a falha removendo o arquivo de saúde dentro de `web2`:

```bash
docker compose exec web2 mv /usr/share/nginx/html/health.txt /usr/share/nginx/html/health.txt.bak
```

2. Aguarde ~5 segundos e verifique o estado:

```bash
curl -sS -u admin:sdtr-lab-2026 "http://localhost:8404/stats;csv" \
  | grep "^web_backends" | cut -d',' -f1,2,18,37
```

Saída esperada:

```text
web_backends,web1,UP,L7OK
web_backends,web2,DOWN,L7STS
web_backends,web3,UP,L7OK
web_backends,BACKEND,UP,
```

O código `L7STS` indica que o HAProxy conectou por TCP, recebeu resposta HTTP, mas o **status code** (`503`) falhou na regra `http-check expect status 200`. O tráfego segue apenas para `web1` e `web3`.

![Painel stats mostrando web2 marcado como DOWN (L7STS/503) por falha no health check HTTP](imagens/03-falha-web2-l7sts.jpg)

3. Restaure o endpoint de saúde:

```bash
docker compose exec web2 mv /usr/share/nginx/html/health.txt.bak /usr/share/nginx/html/health.txt
```

Em cerca de 4 segundos, `web2` volta para `UP` (`L7OK`).

### Verificação de consumo real de memória

```bash
docker stats --no-stream --format "table {{.Name}}\t{{.MemUsage}}\t{{.CPUPerc}}" \
  sdtr-haproxy sdtr-web1 sdtr-web2 sdtr-web3
```

Resultado medido no teste (Ubuntu 24.04):

```text
NAME           MEM USAGE / LIMIT     CPU %
sdtr-haproxy   15.5MiB / 13.33GiB    3.55%
sdtr-web1      12.98MiB / 13.33GiB   0.04%
sdtr-web2      13.06MiB / 13.33GiB   0.00%
sdtr-web3      13.62MiB / 13.33GiB   0.00%
```

---

## 8. Problemas comuns

| Sintoma | Causa | Correção |
| --- | --- | --- |
| `bind: address already in use` na porta `8080` ou `8404` | Outro serviço na máquina já usa a porta | Altere `HAPROXY_HTTP_PORT` ou `HAPROXY_STATS_PORT` no arquivo `.env` e rode `docker compose up -d` |
| HAProxy demora ~12 s para marcar `DOWN` quando um contêiner para | Sem `fastinter`, cada falha de timeout TCP espera `inter + timeout check` | Já resolvido em `haproxy.cfg` com `timeout check 1s` e `fastinter 1s` |
| HAProxy falha ao iniciar se um backend ainda não estiver no DNS | Resolução estática na subida sem `init-addr` | Já resolvido com `resolvers docker_dns init-addr last,libc,none` |
| Navegador mostra sempre o mesmo backend ao apertar F5 | Cache HTTP do navegador ou conexão *keep-alive* reaproveitada | Já mitigado com `Cache-Control: no-store` no NGINX; no navegador, use `Ctrl+Shift+R` ou teste com `curl` |
| `no such file or directory` ao rodar `entrypoint.sh` no Windows | Arquivo `.sh` salvo com quebra de linha CRLF | O repositório usa LF (`.gitattributes`). Se editar no Windows, salve como **LF** |
| Após testar a falha 2, `web2` continua `DOWN` mesmo após reiniciar | O arquivo `health.txt` fica no volume nomeado persistente | Restaure o arquivo ou zere tudo com `docker compose down -v` |

---

## 9. Limpeza

Para parar e remover todos os contêineres, a rede dedicada e os volumes nomeados (deixando o ambiente pronto para recomeçar do zero):

```bash
# Remove contêineres, rede sdtr-haproxy e volumes sdtr-web*-data
docker compose down -v

# Opcional: remove também as imagens baixadas
docker image rm haproxy:3.0.8-alpine nginx:1.27.4-alpine

# Confirmar que não sobrou nenhum recurso
docker ps -a --filter name=sdtr-
docker volume ls --filter name=sdtr-web
docker network ls --filter name=sdtr-haproxy
```

As três últimas consultas devem retornar apenas o cabeçalho, sem nenhum item listado.

---

## 10. Referências

Documentação oficial consultada em dezembro de 2026:

- **HAProxy 3.0 Configuration Manual:** https://docs.haproxy.org/3.0/configuration.html
- **HAProxy 3.0 Management Guide (Stats & Runtime API):** https://docs.haproxy.org/3.0/management.html
- **Imagem oficial do HAProxy no Docker Hub (`haproxy:3.0.8-alpine`):** https://hub.docker.com/_/haproxy
- **NGINX HTTP Load Balancing (comparação de health check passivo vs. ativo):** https://nginx.org/en/docs/http/load_balancing.html
- **Imagem oficial do NGINX no Docker Hub (`nginx:1.27.4-alpine`):** https://hub.docker.com/_/nginx

### Para ir além (fora do escopo da demonstração)

- **Alta disponibilidade do próprio balanceador:** par de HAProxies com **Keepalived (VRRP)** compartilhando um IP virtual para eliminar o ponto único de falha na entrada.
- **Outros algoritmos:** `leastconn` (envia para o servidor com menos conexões ativas — ideal para requisições longas) e `source` (fixa o cliente pelo hash do IP).
- **Pesos e servidor de reserva:** `server web1 web1:8080 weight 2 check` (recebe o dobro do tráfego) e `server web_reserva ... check backup` (só entra se todos os principais caírem).

---

> **Fechamento da demonstração:** balancear carga não serve apenas para dividir trabalho entre máquinas — combinado com *health checks* ativos e *redispatch*, ele desacopla o cliente de servidores individuais e transforma a falha de um nó em um evento transparente, garantindo **disponibilidade** e **tolerância a falhas**.

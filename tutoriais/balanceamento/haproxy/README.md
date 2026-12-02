# Tutorial: Balanceamento de Carga com HAProxy

> Testado em: Dezembro de 2026 (Docker Engine 27+ / Docker Compose v2).

## 1. Visão geral

Em sistemas distribuídos, concentrar todo o tráfego em um único servidor cria um **ponto único de falha (SPOF)** e limita a capacidade de atendimento. O **HAProxy** (High Availability Proxy) resolve esse problema atuando como um **balanceador de carga** e **proxy reverso**: ele recebe as requisições dos clientes e as distribui entre múltiplos servidores backend, monitorando constantemente a saúde de cada nó.

- **Onde entra na arquitetura:** na borda do sistema, entre os clientes e a camada de aplicação (APIs, servidores web ou bancos de dados).
- **Alternativas:** Nginx, Envoy, Traefik e balanceadores em nuvem (AWS ALB/NLB).
- **Quando NÃO usar:** em aplicações muito simples com baixo tráfego onde um único servidor atende com folga, ou quando você precisa de um servidor web completo para servir arquivos estáticos pesados (nesse caso, Nginx é mais indicado).

### Arquitetura da demonstração

```text
                       ┌──────────────────────┐
   Clientes (curl /    │      HAProxy         │  :8404/stats (Painel)
   Navegador da turma) │  (Load Balancer L7)  │
        ─────────────► │      Porta :8080     │
                       └──────────┬───────────┘
                                  │ Rede Docker (haproxy-net)
               ┌──────────────────┼──────────────────┐
               ▼                  ▼                  ▼
        ┌─────────────┐    ┌─────────────┐    ┌─────────────┐
        │    web1     │    │    web2     │    │    web3     │
        │  (whoami)   │    │  (whoami)   │    │  (whoami)   │
        └─────────────┘    └─────────────┘    └─────────────┘
```

---

## 2. Conceitos mínimos

- **Proxy Reverso:** servidor intermediário que recebe requisições dos clientes e as repassa aos servidores internos, ocultando a topologia real da rede.
- **Frontend:** definição de entrada no HAProxy (IP, porta e protocolo) que escuta as conexões dos clientes.
- **Backend:** conjunto de servidores (pool) que efetivamente processam as requisições encaminhadas pelo frontend.
- **Round-Robin:** algoritmo de distribuição circular que envia cada nova requisição para o próximo servidor disponível na lista.
- **Health Check:** verificação periódica enviada pelo balanceador aos backends para confirmar se estão respondendo corretamente.
- **Failover:** retirada automática de um servidor com falha da rotação de tráfego, redirecionando as requisições para os nós saudáveis.
- **Camada 4 (TCP) vs Camada 7 (HTTP):** balanceamento L4 decide o destino apenas por IP/porta; L7 (usado neste tutorial) lê cabeçalhos HTTP, permitindo rotas e health checks mais inteligentes.

---

## 3. Pré-requisitos

- **Sistema Operacional:** Linux (referência), Windows 10/11 (com WSL2) ou macOS.
- **Ferramentas:** Docker Engine 24+ e Docker Compose v2, `curl` e um navegador web.
- **Recursos necessários:** ~50 MB de RAM e ~60 MB de espaço em disco (imagens Alpine/Go ultraleves).

### Portas utilizadas

| Porta no Host | Porta no Contêiner | Serviço | Finalidade |
| :--- | :--- | :--- | :--- |
| `8080` | `80` | HAProxy (Frontend) | Recebe as requisições HTTP balanceadas |
| `8404` | `8404` | HAProxy (Stats) | Painel web de monitoramento em tempo real |

> **Nota para Windows e macOS:** o comando `docker compose` funciona da mesma forma. No Windows, os comandos de teste no terminal devem usar a sintaxe do PowerShell (indicada na Seção 7). Para permitir que colegas acessem seu IP na rede da sala, libere as portas `8080` e `8404` no firewall do sistema operacional.

---

## 4. Instalação

1. Clone o repositório e acesse a pasta do tutorial:
   ```bash
   cd tutoriais/balanceamento/haproxy
   ```

2. Crie o arquivo `.env` a partir do modelo:
   ```bash
   cp .env.example .env
   ```

3. Suba o ambiente completo em segundo plano:
   ```bash
   docker compose up -d
   ```

4. **Verificação:** confirme que os 4 contêineres estão com status `Up`:
   ```bash
   docker compose ps
   ```
   **Saída esperada:**
   ```text
   NAME         IMAGE                   STATUS
   haproxy-lb   haproxy:3.0.7-alpine    Up ...
   web1         traefik/whoami:v1.10.3  Up ...
   web2         traefik/whoami:v1.10.3  Up ...
   web3         traefik/whoami:v1.10.3  Up ...
   ```

---

## 5. Configuração

- **`.env.example`:** define as portas expostas (`8080` e `8404`) e as credenciais (`admin` / `sdtr2026`) do painel de estatísticas sem expor segredos no código.
- **`haproxy.cfg`:**
  - `mode http` e `option httpchk GET /`: ativa o balanceamento em Camada 7 e testa a saúde dos backends via requisição HTTP.
  - `balance roundrobin`: alterna as requisições sequencialmente entre `web1`, `web2` e `web3`.
  - `inter 2s fall 2 rise 2`: checa cada nó a cada 2 segundos; após 2 falhas consecutivas (4 segundos), o nó é removido da rotação (`DOWN`); após 2 sucessos ao voltar, retorna automaticamente (`UP`).
  - `listen stats`: expõe o painel visual em `/stats` com atualização automática a cada 3 segundos.

---

## 6. Demonstração

O roteiro completo com tempos marcados, comandos, participação da turma e Plano B está no arquivo [`roteiro-demo.md`](./roteiro-demo.md).

---

## 7. Verificação e teste de falhas

### Testando o balanceamento (fluxo normal)

Execute 6 requisições seguidas e filtre pelo nome do servidor que respondeu:

**No Linux / macOS (Bash):**
```bash
for i in {1..6}; do curl -s http://localhost:8080 | grep Hostname; done
```

**No Windows (PowerShell):**
```powershell
1..6 | ForEach-Object { curl.exe -s http://localhost:8080 | Select-String "Hostname" }
```

**Saída esperada (alternância Round-Robin):**
```text
Hostname: web1
Hostname: web2
Hostname: web3
Hostname: web1
Hostname: web2
Hostname: web3
```

![Teste de alternância Round-Robin no terminal](./imagens/round-robin.png)

Acesse também o painel visual em `http://localhost:8404/stats` (usuário `admin`, senha `sdtr2026`) e observe os três servidores em verde (`UP`):

![Painel HAProxy com todos os nós ativos](./imagens/stats-up.png)

### Provocando uma falha (Failover)

1. Derrube o servidor `web2`:
   ```bash
   docker compose stop web2
   ```

2. Aguarde ~4 segundos (tempo de 2 *health checks* falharem) e repita o teste:

   **Linux / macOS:**
   ```bash
   for i in {1..6}; do curl -s http://localhost:8080 | grep Hostname; done
   ```

   **Windows (PowerShell):**
   ```powershell
   1..6 | ForEach-Object { curl.exe -s http://localhost:8080 | Select-String "Hostname" }
   ```

   **Saída esperada (zero erros para o cliente, tráfego redistribuído entre `web1` e `web3`):**
   ```text
   Hostname: web1
   Hostname: web3
   Hostname: web1
   Hostname: web3
   Hostname: web1
   Hostname: web3
   ```

3. No painel `http://localhost:8404/stats`, o `web2` aparecerá em vermelho (`DOWN`), enquanto `web1` e `web3` continuam atendendo normalmente:

   ![Painel HAProxy com o nó web2 fora do ar](./imagens/stats-down.png)

4. Recupere o nó e observe-o voltar automaticamente à rotação após ~4 segundos:
   ```bash
   docker compose start web2
   ```

---

## 8. Problemas comuns

- **Contêiner `haproxy-lb` reiniciando em loop com erro `Missing LF on last line, file might have been truncated`:**
  - *Causa:* o HAProxy exige obrigatoriamente uma quebra de linha em branco (`LF`) ao final do arquivo `haproxy.cfg` como medida de segurança contra arquivos truncados. Isso ocorre com frequência ao criar ou editar o arquivo no Windows (`CRLF`).
  - *Correção:* abra o `haproxy.cfg`, adicione uma linha em branco no final, salve com quebra de linha **LF** (no VS Code, altere de `CRLF` para `LF` na barra inferior) e reinicie com `docker compose restart haproxy`.
- **Erro `Missing opening '(' after keyword 'for'` ao testar no Windows:**
  - *Causa:* o loop `for i in {1..6}` é sintaxe de Bash (Linux/macOS) e não funciona no PowerShell.
  - *Correção:* utilize o comando equivalente do PowerShell com `curl.exe` e `Select-String` descrito na Seção 7.
- **Erro `Bind for 0.0.0.0:8080 failed: port is already allocated`:**
  - *Causa:* outro serviço na máquina já usa a porta `8080`.
  - *Correção:* altere `HAPROXY_HTTP_PORT=8081` no arquivo `.env` e rode `docker compose up -d` novamente.
- **Painel `/stats` não aceita login ou retorna erro na inicialização:**
  - *Causa:* o arquivo `.env` não foi criado a partir do `.env.example`.
  - *Correção:* execute `cp .env.example .env` e reinicie com `docker compose up -d --force-recreate`.
- **Colegas na sala não conseguem acessar seu IP:**
  - *Causa:* firewall local bloqueando conexões de entrada ou rede Wi-Fi com isolamento de clientes (*AP Isolation*).
  - *Correção:* libere a porta `8080` no firewall ou use um roteador/hotspot compartilhado.

---

## 9. Limpeza

Para derrubar todos os contêineres, remover a rede dedicada e apagar os volumes criados:

```bash
docker compose down -v
```

---

## 10. Referências

- Documentação oficial do HAProxy 3.0: https://docs.haproxy.org/3.0/configuration.html
- Imagem oficial HAProxy no Docker Hub (tag `3.0.7-alpine`): https://hub.docker.com/_/haproxy
- Imagem `traefik/whoami` (tag `v1.10.3`): https://hub.docker.com/r/traefik/whoami
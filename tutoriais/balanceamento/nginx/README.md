# Tutorial: Nginx — Balanceamento de carga e tolerância a falhas

**Aluno:** @PedroHen2004 · **Issue:** [#67](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/issues/67) · **Área:** Balanceamento de carga e disponibilidade

> Estado do tutorial: testes devem ser executados pelo aluno e por um revisor independente antes da aprovação. A criação da issue não representa autorização do professor.

## 1. Objetivo

Configurar um *reverse proxy* Nginx para distribuir requisições entre **dois servidores HTTP independentes**, simular a falha de um servidor e comprovar a continuidade do atendimento pelo outro. O laboratório é simples, reproduzível e isolado por Docker Compose.

## 2. Fundamentação teórica

Um **balanceador de carga** recebe requisições do cliente e escolhe um servidor de destino. O Nginx usa **round robin** por padrão: distribui novas requisições sequencialmente entre os servidores disponíveis. Um **proxy reverso** representa os servidores perante o cliente. **Tolerância a falhas**, neste exercício, significa que a indisponibilidade de *um backend* não impede respostas do outro; **não** garante a disponibilidade do próprio Nginx, que permanece um ponto único de falha.

Nginx Open Source utiliza detecção **passiva** de falhas: uma tentativa de conexão malsucedida pode desencadear retry e indisponibilidade temporária do backend. Não afirmar que o exemplo utiliza health checks ativos.

## 3. Requisitos e ambiente

- Windows com Docker Desktop e PowerShell 5.1+, **ou** Linux com Docker Engine + Compose plugin.
- Docker Compose, acesso à internet na primeira execução para baixar as imagens `nginx:1.28-alpine`.
- Porta de host `8087` disponível (configurável com `.env`).
- Todos os comandos devem ser executados **nesta pasta**, não na raiz do repositório do professor.

## 4. Arquitetura

```text
                    HTTP :8087
[ Navegador / curl ] ----------> [ NGINX balanceador ]
                                       |       |
                                round robin  retry na falha
                                       |       |
                                 [ web-a ] [ web-b ]
                                   A          B
```

Cada backend é um contêiner Nginx distinto, com uma página HTML que identifica o servidor. Os três contêineres estão na rede privada `rede`. Somente o balanceador publica a porta `127.0.0.1:8087` no computador. Isso evita conflitos com os tutoriais RabbitMQ, NATS e BioIoT.

## 5. Configuração e instalação

No **PowerShell**:

```powershell
Copy-Item .env.example .env -Force
docker compose config --quiet
docker compose up -d
docker compose ps
docker compose exec -T balanceador nginx -t
```

No **Linux**:

```bash
cp .env.example .env
docker compose config --quiet
docker compose up -d
docker compose ps
docker compose exec -T balanceador nginx -t
```

Abra `http://localhost:8087`. Os arquivos principais são `docker-compose.yml`, `nginx.conf` e `site-a/index.html` / `site-b/index.html`.

## 6. Experimento 1 — Balanceamento (2 servidores ativos)

No PowerShell:

```powershell
1..10 | ForEach-Object { $p=(Invoke-WebRequest -UseBasicParsing http://localhost:8087/).Content; if($p -match 'SERVIDOR_A'){'A'}elseif($p -match 'SERVIDOR_B'){'B'} }
```

É esperado ver respostas dos servidores **A e B**. Para verificar cabeçalhos e resposta:

```powershell
curl.exe -i http://localhost:8087/
```

O cabeçalho `X-Laboratorio: NGINX-PEDRO` identifica o balanceador.

## 7. Experimento 2 — Falha e recuperação

No PowerShell:

```powershell
docker compose stop web-a
1..6 | ForEach-Object { (Invoke-WebRequest -UseBasicParsing http://localhost:8087/).Content }
docker compose start web-a
Start-Sleep -Seconds 7
1..10 | ForEach-Object { (Invoke-WebRequest -UseBasicParsing http://localhost:8087/).Content }
```

Durante a falha de A, todas as respostas bem-sucedidas devem vir de **B**. Após a recuperação e a expiração do `fail_timeout=5s`, ambos devem aparecer novamente. Como a detecção é passiva, o primeiro acesso pode iniciar uma tentativa ao servidor indisponível, com repetição automática no outro backend.

## 8. Teste automatizado e evidências

No **Windows**, execute:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\teste.ps1
```

O teste recria somente os três contêineres deste laboratório, verifica os dois servidores, para A, verifica B e restaura A. Registra a sequência em `evidencias/resultado-teste.txt`. O resultado **esperado** é `[APROVADO] ...`, mas só deve ser relatado como realizado depois da execução no computador.

No **Linux**, use os experimentos manuais das seções 6 e 7. Registre capturas reais conforme `imagens/README.md` e atualize `REVISAO-CRUZADA.md` somente após a avaliação independente.

## 9. Solução de problemas, limitações e limpeza

- `502 Bad Gateway`: `docker compose logs --tail 40 balanceador web-a web-b`; `docker compose ps`.
- Porta `8087` ocupada: altere `NGINX_PORT` em `.env`, rode `docker compose up -d`; ajuste URLs nos testes manuais.
- Somente B aparece após recuperação: aguarde pelo menos 7 segundos, confira se A está ativo e refaça 10 requisições.
- O balanceador Nginx não possui redundância; não é um cluster HA.
- O teste não aborda HTTPS, sessões com afinidade ou armazenamento compartilhado.
- Para parar somente este laboratório, `docker compose down` (**sem** `-v`).

## 10. Referências, resultados e entrega

- [Nginx — HTTP Load Balancing](https://nginx.org/en/docs/http/load_balancing.html)
- [Nginx — Passive health checks](https://docs.nginx.com/nginx/admin-guide/load-balancer/http-health-check/)
- [Docker Compose](https://docs.docker.com/compose/)
- [Issue #67](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/issues/67)

**Critérios de validação:** respostas de A e B, somente B após parada de A, A e B após retorno, `nginx -t` válido. **Os resultados devem ser demonstrados pelos logs reais**.

**Revisão:** solicitar que outro aluno reproduza em seu próprio ambiente e publique comentário verdadeiro no Pull Request. A aprovação e o merge final dependem do professor/mantenedor.

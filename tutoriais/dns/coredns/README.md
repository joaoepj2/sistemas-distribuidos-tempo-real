# CoreDNS: descoberta de serviços, cache e tolerância a falhas

**Autor:** Kenzo Ramos Otaguiri  
**Issue:** [#40 — Tutorial: CoreDNS](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/issues/40)

> **Quer reproduzir o laboratório do zero?** Siga o [Tutorial guiado — CoreDNS do zero](TUTORIAL-GUIADO.md), com comandos para Windows, resultados esperados, imagens e explicações passo a passo.

## 1. Visão geral
O DNS permite que clientes localizem serviços por nomes em vez de conhecer seus endereços IP. CoreDNS é um servidor modular: plugins tratam zonas, cache, encaminhamento e logs. O laboratório usa dois servidores autoritativos com uma zona compartilhada, um resolvedor e dois clientes independentes. Se uma autoridade parar, o resolvedor pode consultar a outra. A zona usa endereços de documentação; não existe um servidor HTTP nesses endereços.

![Arquitetura](imagens/arquitetura.svg)

Alternativas: BIND 9 (servidor DNS tradicional), Unbound (resolvedor recursivo) e DNS gerenciado. Não é um substituto para autenticação, armazenamento ou mensageria. A redundância aqui é de processos, não de máquinas físicas: falha do host ou do único resolvedor não está coberta.

## 2. Conceitos mínimos
| Termo | Significado |
|---|---|
| Zona | Conjunto de registros sob um domínio administrado. |
| Autoritativo | Servidor que responde com os dados oficiais de uma zona. |
| A | Associa nome a endereço IPv4. |
| CNAME | Apelido que aponta para outro nome. |
| SRV | Informa destino e porta de um serviço. |
| TTL | Tempo pelo qual uma resposta pode ficar em cache. |
| Cache | Reutilização temporária de respostas. |
| Failover | Uso de um componente alternativo diante de falha. |

## 3. Pré-requisitos
Windows com Docker Desktop (contêineres Linux), Linux ou macOS; Docker Compose com suporte ao comando `docker compose`; conexão para baixar imagens. Sugestão inicial: 2 GB de RAM disponíveis para o Docker e 2 GB de disco; consumo real deve ser medido com `docker stats --no-stream` após a execução. Versões fixadas: CoreDNS 1.14.6 e netshoot v0.13. Validação realizada em 02/12/2026 no Windows com WSL 2, Docker Desktop 4.101.0, Docker Engine 29.10.1 e Docker Compose 5.8.1 (amd64). Na captura de `docker stats --no-stream`, os cinco contêineres consumiram juntos aproximadamente **45,36 MiB de memória**, sem contar a sobrecarga do Docker Desktop e do WSL.

| Serviço | Porta no host | Porta interna |
|---|---|---|
| dns1 | 1053 TCP/UDP | 53 |
| dns2 | 1054 TCP/UDP | 53 |
| resolver | 1055 TCP/UDP | 53 |
| clientes | nenhuma | nenhuma publicada |

As portas são locais ao computador (127.0.0.1). Os clientes usam a rede Docker dedicada. Em outra rede que já utilize 172.30.89.0/24, ajuste a sub-rede e todos os endereços relacionados.

## 4. Instalação
Abra o terminal na pasta deste tutorial. No PowerShell, use `Copy-Item .env.example .env`; no Linux/macOS, `cp .env.example .env`.

```sh
docker compose config
docker compose pull
docker compose up -d
docker compose ps
```

Esperado: cinco serviços em execução. Verifique com `docker compose logs dns1 dns2 resolver`. Não há healthcheck no Compose; as consultas seguintes validam o serviço.

## 5. Configuração
O Compose define os cinco contêineres, as portas e a rede. Os arquivos são montados somente para leitura. O laboratório é stateless: não usa volumes persistentes para dados de aplicações; a zona editável é mantida no diretório `zones/`, e o cache vive em memória.

`config/autoridade.Corefile`: o plugin `file` carrega `zones/db.lab.test` e verifica mudanças no serial a cada 5 segundos. `config/resolver.Corefile`: `forward` encaminha as consultas internas aos dois servidores em ordem, verificando falhas de rede; `cache` guarda respostas por até 30 segundos (respeitando o TTL). Os demais domínios são encaminhados para resolvedores públicos. A zona compartilhada é uma simplificação local: não há replicação AXFR ou IXFR entre as autoridades.

## 6. Demonstração
Execute na pasta do tutorial. Os argumentos de servidor com `@` estão entre aspas para funcionar no PowerShell e em shells Unix. As consultas A, CNAME, SRV e externas foram validadas no ambiente descrito.

```sh
docker compose exec -T cliente1 dig "@172.30.89.11" app.lab.test A
docker compose exec -T cliente2 dig "@172.30.89.12" app.lab.test A
docker compose exec -T cliente1 dig "@172.30.89.13" app.lab.test A
docker compose exec -T cliente2 dig "@172.30.89.13" www.lab.test A +noall +answer
docker compose exec -T cliente2 dig "@172.30.89.13" _http._tcp.lab.test SRV +noall +answer
docker compose exec -T cliente1 dig "@172.30.89.13" example.com A +short
```

Esperado: `192.0.2.10` para app; CNAME para app e seu A na consulta www; SRV com prioridade 10, peso 5, porta 8080 e alvo app. A última consulta depende de Internet e pode retornar IPs variáveis.

Para comparar o cache, execute no PowerShell:

```powershell
docker compose restart resolver
docker compose exec cliente1 dig "@172.30.89.13" app.lab.test A +noall +answer +stats
Start-Sleep -Seconds 5
docker compose exec cliente2 dig "@172.30.89.13" app.lab.test A +noall +answer +stats
```

Em Linux/macOS, substitua `Start-Sleep -Seconds 5` por `sleep 5`. Na validação, o primeiro cliente recebeu TTL 30 e tempo de consulta de 4 ms; o segundo recebeu TTL 25 e tempo de 0 ms (resolução do cronômetro do dig). A redução do TTL é evidência do cache compartilhado. A flag `aa` nas consultas diretas confirma resposta autoritativa.

## 7. Verificação e teste de falhas
### Falha de um nó
```powershell
docker compose stop dns1
docker compose ps -a
docker compose exec cliente1 dig "@172.30.89.11" app.lab.test A +time=2 +tries=1
docker compose restart resolver
docker compose exec cliente2 dig "@172.30.89.13" app.lab.test A +time=10 +tries=1
docker compose start dns1
docker compose ps
docker compose exec cliente1 dig "@172.30.89.11" app.lab.test A
```

A consulta direta ao DNS 1 parado deve falhar; continue com os comandos seguintes. O reinício do resolvedor limpa o cache. No teste real, a consulta pelo resolvedor retornou `NOERROR`, TTL 30, IP `192.0.2.10` e tempo de 2004 ms com DNS 1 parado. A resposta é compatível com o encaminhamento ao DNS 2 após erro de transporte. Após religar DNS 1, todos os cinco serviços estavam ativos e a consulta direta voltou a responder com `NOERROR` em 0 ms. A falha do resolvedor ou do host não está coberta por este desenho.

### Mudança de registro e TTL
Com os dois nós ativos, o procedimento abaixo altera temporariamente o arquivo de zona, aumenta o serial SOA e demonstra que o resolvedor mantém a resposta anterior até a expiração do TTL. Ao final, restaura o arquivo original e reinicia os serviços para voltar ao estado inicial. Execute no PowerShell, na pasta do tutorial, com a zona original (serial `2026120201`).

```powershell
$zona = (Resolve-Path ".\zones\db.lab.test").Path
$original = [System.IO.File]::ReadAllBytes($zona)
try {
    docker compose restart resolver
    Write-Host "=== 1. CONSULTA ORIGINAL ==="
    docker compose exec cliente1 dig "@172.30.89.13" app.lab.test A +noall +answer
    $conteudo = [System.IO.File]::ReadAllText($zona)
    $conteudo = $conteudo.Replace("192.0.2.10", "192.0.2.20")
    $conteudo = $conteudo.Replace("2026120201", "2026120202")
    [System.IO.File]::WriteAllText($zona, $conteudo)
    Start-Sleep -Seconds 8
    Write-Host "=== 2. DNS COM NOVO IP ==="
    docker compose exec cliente1 dig "@172.30.89.11" app.lab.test A +noall +answer
    Write-Host "=== 3. RESOLVER COM CACHE ==="
    docker compose exec cliente2 dig "@172.30.89.13" app.lab.test A +noall +answer
    Start-Sleep -Seconds 35
    Write-Host "=== 4. CACHE EXPIRADO ==="
    docker compose exec cliente2 dig "@172.30.89.13" app.lab.test A +noall +answer
}
finally {
    [System.IO.File]::WriteAllBytes($zona, $original)
    docker compose restart dns1 dns2 resolver
    Write-Host "=== 5. CONFIGURACAO RESTAURADA ==="
    docker compose exec cliente1 dig "@172.30.89.13" app.lab.test A +noall +answer
}
```

No teste real, o servidor autoritativo passou a responder `192.0.2.20` (TTL 30), enquanto o resolvedor ainda respondeu `192.0.2.10` (TTL 22). Após a expiração do cache, a resposta foi `192.0.2.20` (TTL 30). A restauração devolveu `192.0.2.10` (TTL 30). Isso ilustra a janela de desatualização causada pelo cache, sem pressupor replicação de zona entre máquinas. Em Linux/macOS, o mesmo experimento pode ser reproduzido editando o arquivo de zona e usando `sleep` nos intervalos indicados; restaure o arquivo e reinicie os serviços ao final.

### Resultados observados em 02/12/2026

| Teste | Resultado observado | Evidência |
|---|---|---|
| DNS 1 | NOERROR, 192.0.2.10, TTL 30, 55 ms | [Captura 02](imagens/02-teste-dns1.png) |
| DNS 2 | NOERROR, 192.0.2.10, TTL 30, 0 ms | [Captura 03](imagens/03-teste-dns2.png) |
| Resolver | NOERROR, 192.0.2.10, TTL 30, 0 ms | [Captura 04](imagens/04-teste-resolver.png) |
| Cache compartilhado | TTL 30 → 25; 4 → 0 ms | [Captura 05](imagens/05-teste-cache.png) |
| Falha DNS 1 | Exited (0), timeout na consulta direta; resolver NOERROR em 2004 ms | [Captura 06](imagens/06-teste-failover.png) |
| Recuperação e cinco contêineres ativos | DNS 1 NOERROR, 192.0.2.10, 0 ms; cinco serviços Up | [Captura 07](imagens/07-recuperacao-dns1.png) |
| CNAME | www.lab.test → app.lab.test → 192.0.2.10; NOERROR, 0 ms | [Captura 08](imagens/08-teste-cname.png) |
| SRV | Prioridade 10, peso 5, porta 8080, alvo app.lab.test; NOERROR, 4 ms | [Captura 09](imagens/09-teste-srv.png) |
| DNS externo | example.com retornou 172.66.147.243 e 104.20.23.154 nessa consulta | [Captura 10](imagens/10-dns-externo.png) |
| Recursos | 45,36 MiB de memória e 0,04% de CPU somada na captura | [Captura 11](imagens/11-consumo-recursos.png) |
| Alteração de registro e TTL | Original .10; autoridade .20; cache .10 (22 s); após expiração .20; restaurado .10 | [Captura 12](imagens/12-alteracao-ttl.png) |

Consumo de memória por contêiner: resolver 11,54 MiB; dns1 11,01 MiB; dns2 11,48 MiB; cliente1 9,641 MiB; cliente2 1,684 MiB. A captura representa uma medição pontual, não um teste de carga.

![Teste do cache](imagens/05-teste-cache.png)

![Teste de falha](imagens/06-teste-failover.png)

![Recuperação do DNS 1](imagens/07-recuperacao-dns1.png)

Os testes mostram resolução de nomes, cache e tolerância à falha de uma autoridade DNS. As autoridades usam o mesmo arquivo de zona montado no host, não replicação independente. Os tempos são medidas individuais, não um benchmark.

![Alteração de registro e expiração do TTL](imagens/12-alteracao-ttl.png)

![Consumo de recursos](imagens/11-consumo-recursos.png)

**Limites da validação:** os testes foram realizados em um único computador Windows. A revisão cruzada por outro aluno e a reprodução independente em outra máquina ainda não foram comprovadas. A configuração não oferece alta disponibilidade contra a falha do resolvedor único ou do computador hospedeiro.

## 8. Problemas comuns
| Sintoma possível | Diagnóstico e correção |
|---|---|
| Porta ocupada | Alterar a porta correspondente no `.env`. |
| SERVFAIL | Conferir logs, endereços internos e sintaxe do arquivo de zona. |
| Zona não atualiza | Aumentar o serial SOA e aguardar o reload. |
| Consulta externa falha | Conferir conexão, firewall e acesso aos resolvedores externos. |
| Rede em conflito | Ajustar a sub-rede e endereços correspondentes. |

Problemas reais encontrados durante a preparação e execução:

- O Docker Desktop não instalou inicialmente porque a Plataforma de Máquina Virtual do Windows estava desabilitada. Foi executado `wsl --install` em PowerShell administrativo, seguido da configuração do Docker com WSL 2.
- O PowerShell interpretou `@172.30.89.11` sem aspas como sintaxe própria e retornou `ParserError`. A correção foi colocar o argumento inteiro entre aspas, como `"@172.30.89.11"`.
- O aviso `recursion requested but not available` nas consultas internas não indica falha: a resposta autoritativa foi retornada com `NOERROR`.

As demais situações da tabela são hipóteses de diagnóstico.

## 9. Limpeza
```sh
docker compose down -v --remove-orphans
docker compose ps -a
```
O comando remove os contêineres, a rede e eventuais volumes gerenciados pelo projeto. Os arquivos do tutorial permanecem no disco. Para voltar à zona inicial, restaure o conteúdo versionado de `zones/db.lab.test`. Não remova volumes de outros projetos.

## 10. Referências
Documentação oficial consultada para a elaboração, versão-alvo CoreDNS 1.14.6:
- https://coredns.io/manual/installation/
- https://coredns.io/plugins/file/
- https://coredns.io/plugins/cache/
- https://coredns.io/plugins/forward/
- https://coredns.io/2026/07/10/coredns-1.14.6-release/
- https://github.com/nicolaka/netshoot
- https://docs.docker.com/compose/

## Evidência complementar - Teste de limpeza

Teste realizado em 02/12/2026.

- Cinco contêineres removidos com sucesso.
- Rede coredns_dns-lab removida.
- Nenhum contêiner do laboratório restante.
- Arquivos de configuração preservados.

**Resultado: aprovado.**

![Teste de limpeza](imagens/13-teste-limpeza.png)

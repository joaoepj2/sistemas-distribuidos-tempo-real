# Tutorial guiado — CoreDNS do zero

Aprenda a montar e testar um pequeno sistema DNS distribuído usando Docker, mesmo que nunca tenha trabalhado com contêineres. Este guia é o caminho prático da atividade; para detalhes técnicos, consulte o [README](README.md).

**Ambiente de referência:** Windows, PowerShell, WSL 2 e Docker Desktop. Testes realizados em 02/12/2026. Os resultados de exemplo e imagens são da execução original do laboratório; os tempos e alguns IPs externos podem variar. Os comandos abaixo devem ser executados um bloco por vez.

## Seu roteiro

- [ ] Preparar o computador
- [ ] Baixar os arquivos
- [ ] Iniciar os cinco contêineres
- [ ] Consultar os registros A, CNAME e SRV
- [ ] Testar resolução externa e cache
- [ ] Simular a falha e recuperar um servidor
- [ ] Alterar um registro e observar o TTL
- [ ] Conferir os recursos e limpar o ambiente

> O checklist serve como referência de progresso. Marque os itens na sua cópia local, se desejar. Não é necessário abrir um PR nem alterar o repositório do professor para executar o laboratório.

## 1. Preparar o computador

Se já tiver Docker funcionando, avance para a verificação. Caso contrário, no Windows:

1. Abra o PowerShell como administrador e execute `wsl --install`. Se solicitado, reinicie o computador e conclua a configuração do Ubuntu. Se o WSL já estiver instalado, não é necessário reinstalá-lo.
2. Baixe o [Docker Desktop](https://www.docker.com/products/docker-desktop/) e instale com o backend WSL 2. Abra o programa e confira se o mecanismo Docker está em execução. Se a instalação indicar que a Plataforma de Máquina Virtual não está habilitada, volte ao passo anterior.
3. Instale o [Git](https://git-scm.com/download/win) para baixar o projeto. O [Visual Studio Code](https://code.visualstudio.com/download) é opcional e ajuda a visualizar os arquivos.

![Docker Desktop com o mecanismo em execução](imagens/00-docker-desktop.webp)

### Verificar a instalação

No PowerShell normal, execute:

```powershell
docker --version
docker compose version
git --version
docker run hello-world
```

**O que devo ver?** As versões dos programas e a mensagem `Hello from Docker!`. Na primeira execução, o Docker precisa baixar a imagem. Se o comando não encontrar o Docker, confira a instalação e reabra o terminal. Se não conseguir falar com o daemon, abra o Docker Desktop e confira o status do mecanismo.

## 2. Baixar o laboratório

Escolha um diretório de sua preferência (por exemplo, `D:\Projetos` ou a pasta de usuário). Execute os comandos a partir de uma pasta em que ainda não exista um clone chamado `sistemas-distribuidos-tempo-real`:

```powershell
git clone --branch trabalho-coredns https://github.com/kenzo12032/sistemas-distribuidos-tempo-real.git
cd sistemas-distribuidos-tempo-real\tutoriais\dns\coredns
```

Esta opção utiliza a branch da [entrega #41](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/pull/41), enquanto estiver disponível. Depois de o trabalho ser integrado ao repositório principal, também será possível clonar `https://github.com/joaoepj2/sistemas-distribuidos-tempo-real.git` e acessar a mesma pasta na branch `main`.

Se você já baixou a versão correta do projeto, apenas entre em `tutoriais/dns/coredns` no terminal. Se preferir, abra a pasta no VS Code com `code .`.

Confira o conteúdo:

```powershell
Get-ChildItem -Force
```

**O que devo ver?** `docker-compose.yml`, `.env.example`, `README.md`, as pastas `config`, `zones` e `imagens`, entre outros arquivos. Todos os comandos Docker Compose a seguir são executados nessa pasta.

## 3. Entender o ambiente antes de executar

![Diagrama da arquitetura](imagens/arquitetura.svg)

| Componente | Endereço interno | Para que serve |
|---|---|---|
| `dns1` | `172.30.89.11` | Servidor que responde pela zona `lab.test` |
| `dns2` | `172.30.89.12` | Segundo servidor com a mesma zona |
| `resolver` | `172.30.89.13` | Encaminha consultas e mantém cache |
| `cliente1` | Automático | Faz consultas usando `dig` |
| `cliente2` | Automático | Segundo cliente independente |

Os cinco contêineres compartilham a rede Docker `dns-lab`. Os dois servidores autoritativos leem o mesmo arquivo de zona no computador hospedeiro. Não há replicação independente entre servidores. A zona usa endereços reservados para documentação: o laboratório testa DNS, não um servidor HTTP real.

## 4. Iniciar o ambiente

Crie o arquivo local de configuração apenas se ainda não existir:

```powershell
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
docker compose config
docker compose up -d
docker compose ps
```

**O que devo ver?** O primeiro comando do Compose deve mostrar a configuração sem erros. O `up -d` baixa as imagens e inicia os serviços em segundo plano. No `ps`, os cinco serviços devem aparecer como `Up`.

![Cinco contêineres ativos após recuperação do DNS 1](imagens/07-recuperacao-dns1.png)

As portas do host são 1053 (DNS 1), 1054 (DNS 2) e 1055 (resolver), em TCP e UDP, limitadas ao próprio computador. As consultas de teste usam os IPs internos. Se algum contêiner parar, execute `docker compose ps -a` e `docker compose logs dns1 dns2 resolver` para investigar. A configuração usa CoreDNS 1.14.6 e netshoot v0.13.

## 5. Fazer sua primeira consulta DNS

O `dig` já está instalado dentro dos clientes; não é necessário instalá-lo no Windows. Ele pergunta a um servidor DNS qual registro corresponde a um nome.

```powershell
docker compose exec cliente1 dig "@172.30.89.11" app.lab.test A
```

**O que devo ver?** `status: NOERROR`, o registro A com endereço `192.0.2.10` e TTL de 30 segundos. O campo `SERVER` indica que o DNS 1 respondeu.

![Consulta real ao DNS 1](imagens/02-teste-dns1.png)

Agora consulte o segundo servidor e, depois, o resolvedor:

```powershell
docker compose exec cliente2 dig "@172.30.89.12" app.lab.test A
docker compose exec cliente1 dig "@172.30.89.13" app.lab.test A
```

**O que devo ver?** O mesmo IP nos três caminhos. Confira [DNS 2](imagens/03-teste-dns2.png) e [resolvedor](imagens/04-teste-resolver.png) nos testes originais.

> Se o PowerShell mostrar `ParserError` relacionado ao símbolo `@`, coloque o argumento inteiro entre aspas, como nos exemplos. O aviso `recursion requested but not available` é esperado para as consultas internas deste laboratório quando a resposta autoritativa é retornada normalmente.

## 6. Descobrir serviços e resolver nomes externos

### Apelido (CNAME)

```powershell
docker compose exec cliente2 dig "@172.30.89.13" www.lab.test A
```

**Resultado esperado:** `www.lab.test` aponta para `app.lab.test`, cujo IP é `192.0.2.10`.

![Registro CNAME](imagens/08-teste-cname.png)

### Descoberta de serviço (SRV)

```powershell
docker compose exec cliente2 dig "@172.30.89.13" _http._tcp.lab.test SRV
```

**Resultado esperado:** prioridade 10, peso 5, porta 8080 e destino `app.lab.test`. O registro informa onde um serviço poderia ser encontrado; não comprova que há uma aplicação HTTP ativa.

![Registro SRV](imagens/09-teste-srv.png)

### Encaminhamento externo

```powershell
docker compose exec cliente1 dig "@172.30.89.13" example.com A +short
```

**Resultado esperado:** um ou mais endereços IPv4. Os valores podem mudar, e esta consulta depende de acesso aos resolvedores externos configurados. [Exemplo real](imagens/10-dns-externo.png).

## 7. Observar o cache compartilhado

Reinicie somente o resolvedor para limpar o cache. Execute o bloco inteiro, pois o intervalo entre consultas é parte do experimento:

```powershell
docker compose restart resolver
docker compose exec cliente1 dig "@172.30.89.13" app.lab.test A +noall +answer +stats
Start-Sleep -Seconds 5
docker compose exec cliente2 dig "@172.30.89.13" app.lab.test A +noall +answer +stats
```

**O que devo ver?** A primeira resposta com TTL 30; a segunda, cerca de 25 segundos. Ambas retornam o mesmo IP. No teste original, os tempos foram 4 ms e 0 ms, respectivamente. Um resultado de 0 ms significa que a consulta levou menos que a resolução do cronômetro exibido, não que o processamento foi instantâneo.

![Cache compartilhado entre os dois clientes](imagens/05-teste-cache.png)

**Por que isso acontece?** O cache é do resolvedor, não dos clientes. O segundo cliente reutiliza a resposta temporária obtida na primeira consulta. O TTL diminui até o vencimento.

## 8. Simular uma falha e recuperar o servidor

### 8.1 Desligar somente o DNS 1

```powershell
docker compose stop dns1
docker compose ps -a
docker compose exec cliente1 dig "@172.30.89.11" app.lab.test A +time=2 +tries=1
```

**O que devo ver?** `dns1` com status `Exited` e a consulta direta falhando com timeout ou ausência de resposta. Esse erro é proposital. Não desligue o DNS 2.

### 8.2 Consultar com um servidor indisponível

```powershell
docker compose restart resolver
docker compose exec cliente2 dig "@172.30.89.13" app.lab.test A +time=10 +tries=1
```

**O que devo ver?** `NOERROR` e `192.0.2.10`, mesmo com o DNS 1 parado. A reinicialização limpa o cache, portanto a resposta não depende de uma consulta anterior. Na execução original, foram 2004 ms: o tempo é compatível com a tentativa ao primeiro servidor e o encaminhamento ao segundo.

![Falha do DNS 1 e consulta bem-sucedida pelo resolvedor](imagens/06-teste-failover.png)

### 8.3 Recuperar o DNS 1

```powershell
docker compose start dns1
docker compose ps
docker compose exec cliente1 dig "@172.30.89.11" app.lab.test A
```

**O que devo ver?** Cinco serviços `Up` e uma resposta `NOERROR` com `192.0.2.10` novamente. [Captura da recuperação](imagens/07-recuperacao-dns1.png).

**O que aprendemos?** O serviço tolera a falha de um servidor autoritativo. Não tolera, nesse desenho, a queda do único resolvedor ou do computador que hospeda o laboratório.

## 9. Alterar um registro e observar a expiração do TTL

Esse experimento altera temporariamente o arquivo de zona. O comando aumenta o serial SOA para que os servidores recarreguem os registros e restaura o arquivo original ao final. Use somente a zona original do laboratório, com serial `2026120201` e IP `192.0.2.10`, e mantenha os dois DNS ativos.

Copie o bloco completo para o PowerShell:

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

Compare sua saída:

| Etapa | IP esperado | TTL observado na execução original |
|---|---|---:|
| Consulta inicial | `192.0.2.10` | 30 s |
| DNS atualizado | `192.0.2.20` | 30 s |
| Resolvedor com cache | `192.0.2.10` | 22 s |
| Após expiração | `192.0.2.20` | 30 s |
| Configuração restaurada | `192.0.2.10` | 30 s |

![Alteração de registro e expiração do TTL](imagens/12-alteracao-ttl.png)

Se a atualização não aparecer após 8 segundos, confira o serial e os logs. Uma máquina mais lenta pode precisar de mais tempo; se isso interferir na janela do cache, reinicie o experimento após restaurar a zona. Se o terminal for encerrado abruptamente, confira se o arquivo voltou ao conteúdo original antes de repetir. Em uma cópia de laboratório sem alterações próprias, `git restore -- zones/db.lab.test` restaura a versão do repositório; reinicie os serviços em seguida.

**O que aprendemos?** Uma alteração autoritativa não invalida instantaneamente a resposta já armazenada em cache. O dado antigo pode continuar sendo retornado até o TTL expirar.

## 10. Medir recursos e encerrar

```powershell
docker stats --no-stream
```

Na execução original, os cinco contêineres consumiram cerca de **45,36 MiB** de RAM somados, sem incluir Docker Desktop e WSL. A captura é uma medição pontual, não um teste de carga.

![Consumo de recursos](imagens/11-consumo-recursos.png)

Ao terminar, encerre somente este projeto, a partir da pasta `coredns`:

```powershell
docker compose down -v --remove-orphans
docker compose ps -a
```

**Resultado esperado:** os cinco contêineres e a rede deste projeto são removidos; a lista de serviços fica vazia. O comando também remove eventuais volumes gerenciados pelo projeto. Os arquivos locais permanecem. Não use comandos globais de limpeza do Docker, pois podem afetar outros trabalhos.

O procedimento de limpeza foi executado e validado em 02/12/2026. A revisão cruzada por outro aluno e a reprodução independente também não foram comprovadas.

## 11. Se algo não funcionar

| Sintoma | O que fazer |
|---|---|
| Docker Desktop não inicia | Verificar WSL 2 e Plataforma de Máquina Virtual. |
| `@172...` gera erro no PowerShell | Manter o argumento de servidor entre aspas. |
| Porta ocupada | Alterar a porta correspondente no `.env` e recriar os serviços. |
| Conflito na rede `172.30.89.0/24` | Ajustar sub-rede, IPs do Compose, zona, resolver e comandos de teste de maneira consistente. |
| `SERVFAIL` ou ausência de resposta | Conferir `docker compose ps -a` e `docker compose logs dns1 dns2 resolver`. |
| DNS externo não responde | Verificar a rede e o firewall; os testes internos não dependem da Internet após o download. |
| Zona não atualiza | Conferir o serial SOA e o intervalo de recarga de 5 segundos. |

Para Linux/macOS, use `cp .env.example .env` se o arquivo local não existir, `sleep 5` em vez de `Start-Sleep -Seconds 5` e caminhos com `/`. O experimento do passo 9 usa PowerShell; sua adaptação para esses sistemas não foi validada neste trabalho. O restante do laboratório foi validado somente no Windows.

## Conclusão

Se você conseguiu consultar os dois DNS, observar o TTL diminuir, obter uma resposta durante a falha e ver a zona atualizada depois da expiração do cache, você reproduziu os principais resultados do trabalho. Compare sua própria saída com as imagens, em vez de usar as imagens originais como evidência de uma nova execução.

[Voltar à documentação técnica](README.md) · [Roteiro resumido](roteiro-demo.md) · [Entrega original](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/pull/41)

## Evidência complementar - Teste de limpeza

Teste realizado em 02/12/2026.

- Cinco contêineres removidos com sucesso.
- Rede coredns_dns-lab removida.
- Nenhum contêiner do laboratório restante.
- Arquivos de configuração preservados.

**Resultado: aprovado.**

![Teste de limpeza](imagens/13-teste-limpeza.png)

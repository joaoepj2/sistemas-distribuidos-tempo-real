# Tutorial: etcd, um cluster de 3 nós com consenso Raft

**Autor:** Luiz Vinícius Gazarra Wilsen · **Disciplina:** Sistemas Distribuídos e de Tempo Real
**Software:** etcd v3.6.15 · **Tema:** consenso e configuração compartilhada
**Data em que o tutorial foi testado do zero:** 01/12/2026
**Tempo estimado para seguir este tutorial:** cerca de 15 minutos

> As saídas de exemplo abaixo foram geradas com o etcd v3.6.15. Os IDs, tempos e
> números de revisão mudam a cada execução; o que importa é o formato e o comportamento.

---

## 1. Visão geral

**O problema.** Várias máquinas precisam concordar sobre uma pequena porção de dados
críticos (configuração de uma aplicação, quem é o líder, quais instâncias de um serviço
estão no ar, quem detém um _lock_), mesmo quando algumas máquinas falham. Se cada
máquina guardasse sua própria cópia, as cópias divergiriam.

**O que o etcd faz.** É um banco chave-valor distribuído e **fortemente consistente**. Os
nós formam um cluster e usam o algoritmo de consenso **Raft**: um nó é eleito líder,
toda escrita passa por ele e só é confirmada depois de replicada para a **maioria**
dos nós. O resultado é que qualquer cliente que leia depois de uma escrita confirmada
enxerga esse valor, e o cluster segue funcionando enquanto a maioria estiver viva.

**Onde é usado.** O Kubernetes guarda todo o estado do cluster no etcd. Também serve para
descoberta de serviços, eleição de líder e _locks_ distribuídos.

**Quando usar**
- Dados pequenos que exigem consistência forte (configuração, metadados, coordenação).
- Quando você precisa de _watch_ (ser avisado de mudanças) e de chaves com expiração (_lease_).

**Quando não usar**
- Grandes volumes de dados ou arquivos: o limite padrão do banco é de cerca de 2 GB
  (aparece como `QUOTA` na saída de `endpoint status`).
- Alta taxa de escrita ou cache: todo `put` espera confirmação da maioria, então é mais
  lento que um banco de nó único.
- Quando disponibilidade importa mais que consistência (veja o teste de perda de quórum
  na seção 7: sem maioria, o etcd **recusa escritas** em vez de aceitar dados divergentes).

**Alternativas parecidas:** ZooKeeper (consenso com o protocolo Zab) e Consul (também usa
Raft, com descoberta de serviços e verificações de saúde embutidas).

**Arquitetura deste laboratório**

![Arquitetura do laboratório: 3 nós etcd na rede etcd-net, um cliente etcdctl e um colega acessando pelas portas do anfitrião](imagens/arquitetura.svg)

---

## 2. Conceitos mínimos

| Conceito | Em uma frase |
|---|---|
| **Membro (nó)** | Cada processo etcd do cluster. Aqui são três: `etcd1`, `etcd2`, `etcd3`. |
| **Raft** | Algoritmo de consenso: elege um líder e replica um log ordenado de escritas entre os nós. |
| **Líder e mandato (_term_)** | Só o líder aceita escritas. Cada eleição inicia um novo mandato, um número que só cresce. Se o líder cai, o mandato aumenta. |
| **Quórum** | A maioria dos nós: `⌊n/2⌋ + 1`. Com 3 nós o quórum é 2, então o cluster tolera **1** falha. Com 2 nós vivos de 3 ainda escreve; com 1 de 3, não. |
| **Revisão (_revision_)** | Contador global que aumenta a cada escrita. Permite saber a ordem das mudanças e ler versões antigas. |
| **Watch** | O cliente se inscreve em uma chave (ou prefixo) e é avisado a cada mudança, sem ficar consultando. |
| **Lease (TTL)** | Chave com prazo de validade: some sozinha se o prazo expirar. Útil para saber que um serviço morreu. |
| **Leitura linearizável × serializável** | Por padrão, leituras passam pelo consenso e são sempre atuais. Com `--consistency=s` o nó responde com o que tem localmente: mais rápido e funciona sem quórum, mas pode estar desatualizado. |

---

## 3. Pré-requisitos

| Item | Requisito |
|---|---|
| Sistema | Linux (referência), macOS ou Windows com WSL2 |
| Docker | Docker Engine com **Docker Compose v2** (o comando é `docker compose`, com espaço) |
| Memória | Cada nó do etcd usou cerca de 37 MB em repouso nos testes. Reserve ~500 MB livres contando o Docker |
| Disco | Menos de 200 MB (imagem + dados) |
| Portas livres no computador | `12379`, `22379`, `32379` (podem ser trocadas no `.env`) |
| Rede | Acesso ao registro `gcr.io` para baixar a imagem (plano B na seção 8) |

Confira o Docker:

```bash
docker --version
docker compose version
```

---

## 4. Instalação

Todos os comandos são executados **dentro desta pasta** (`tutoriais/consenso/etcd`).

```bash
# 1. Copie as variáveis de ambiente (o Compose só lê o arquivo chamado ".env")
cp .env.example .env

# 2. Baixe a imagem (opcional, mas evita surpresas durante a demonstração)
docker compose pull

# 3. Suba o cluster de 3 nós em segundo plano
docker compose up -d

# 4. Aguarde ~15 segundos e confira
docker compose ps
```

**Resultado esperado:** três serviços (`etcd1`, `etcd2`, `etcd3`) com `STATUS` igual a
`Up ... (healthy)`. Nos primeiros segundos aparece `(health: starting)`; é normal, porque
o health check só passa quando existe quórum.

Para não digitar o comando longo toda vez, crie um atalho para o cliente
(vale só para o terminal atual):

```bash
alias etcdctl='docker compose run --rm etcdctl'
```

> **Windows:** `alias` não existe no PowerShell. Use WSL2 ou Git Bash, ou digite o comando
> completo `docker compose run --rm etcdctl ...`.

Teste rápido:

```bash
etcdctl endpoint health
```

```text
http://etcd1:2379 is healthy: successfully committed proposal: took = 5.6ms
http://etcd2:2379 is healthy: successfully committed proposal: took = 2.6ms
http://etcd3:2379 is healthy: successfully committed proposal: took = 4.1ms
```

---

## 5. Configuração

Toda a configuração está no [`docker-compose.yml`](docker-compose.yml) (comentado linha
a linha) e no [`.env.example`](.env.example). O essencial:

| Parâmetro | Valor | Por que importa |
|---|---|---|
| `--name` | `etcd1`, `etcd2`, `etcd3` | Identifica o membro; precisa bater com o `--initial-cluster`. |
| `--initial-cluster` | os 3 nós e suas URLs de _peer_ | Lista de membros que formam o cluster no primeiro boot. |
| `--initial-cluster-token` | `sdtr-etcd-lab` | "Nome" do cluster; evita que nós de clusters diferentes se misturem. |
| `--initial-cluster-state` | `new` | Informa que o cluster está sendo criado agora. Só vale no primeiro boot; ao reiniciar, o nó usa os dados que já tem no volume. |
| `--listen-client-urls` | `http://0.0.0.0:2379` | Escuta clientes em todas as interfaces do contêiner. |
| `--advertise-client-urls` | `http://etcdN:2379` | Endereço que o nó informa aos clientes; usa o nome do serviço, que o Docker resolve na rede interna. |
| `--listen-peer-urls` | `http://0.0.0.0:2380` | Porta em que os nós conversam entre si (Raft). **Não é publicada** no computador. |
| `--data-dir` | `/etcd-data` (volume nomeado) | Log Raft e dados. Sem o volume, o nó perderia tudo ao ser recriado. |

**Valores padrão do Raft** (não alterados aqui): intervalo de _heartbeat_ de 100 ms e
_election timeout_ de 1000 ms. É por isso que, quando o líder cai, uma nova eleição
acontece em cerca de 1 a 2 segundos.

**Decisões de laboratório**
- Versão fixa da imagem (`v3.6.15`), nunca `latest`.
- Rede própria (`etcd-net`) e volumes nomeados; nada é gravado fora do Docker.
- **Sem TLS e sem autenticação**, para manter o foco no consenso. Em produção seria
  obrigatório ligar os dois, e por isso este laboratório não tem senhas.
- O serviço `etcdctl` é um cliente que roda sob demanda (profile `tools`) e fala com os
  três nós. Assim ele continua funcionando mesmo quando um nó cai.

**Atenção:** como o serviço `etcdctl` já define `ETCDCTL_ENDPOINTS`, **não passe
`--endpoints=...` junto**: o etcdctl aborta com o erro `conflicting environment variable
is shadowed by corresponding command-line flag`. Para consultar um único nó, troque a
variável:

```bash
docker compose run --rm -e ETCDCTL_ENDPOINTS=http://etcd2:2379 etcdctl get /config/app/mensagem
```

---

## 6. Demonstração em sala

O roteiro completo, com tempos, falas e plano B, está em
[`roteiro-demo.md`](roteiro-demo.md). Resumo dos três atos (15 minutos):

| Ato | Tempo | O que acontece |
|---|---|---|
| **1. Subir** | 3 min | `docker compose up -d`, conferir os 3 nós saudáveis e identificar o líder com `bash status.sh`. |
| **2. Funcionar** | 7 min | Gravar e ler chaves, ler a mesma chave de outro nó, acompanhar mudanças com `watch` e deixar um colega escrever do notebook dele. |
| **3. Falhar** | 5 min | Derrubar o líder e ver uma nova eleição; derrubar um segundo nó e ver o cluster recusar escritas; religar tudo e ver a recuperação. |

Fechamento: relacionar o que foi visto com **consenso e tolerância a falhas** (escolha de
consistência em vez de disponibilidade quando falta quórum).

---

## 7. Verificação e testes de falha

### 7.1. Cluster saudável

`bash status.sh` resume quem é o líder e em que mandato o cluster está:

```bash
bash status.sh
```

```text
http://etcd1:2379        lider=false mandato(term)=2
http://etcd2:2379        lider=false mandato(term)=2
http://etcd3:2379        lider=true  mandato(term)=2
```

Exatamente **um** nó deve ser o líder (qual deles varia). O mandato costuma começar em 2.
Para ver a visão completa (versão, tamanho do banco, índice Raft):
`etcdctl endpoint status -w table`. Para listar os membros: `etcdctl member list -w table`.

### 7.2. Escrever, ler e replicar

```bash
etcdctl put /config/app/mensagem "ola turma"
etcdctl put /config/app/versao "1"
etcdctl get /config/ --prefix
```

```text
OK
OK
/config/app/mensagem
ola turma
/config/app/versao
1
```

Leia a mesma chave direto de **outro nó** (prova que o dado foi replicado):

```bash
docker compose run --rm -e ETCDCTL_ENDPOINTS=http://etcd2:2379 etcdctl get /config/app/mensagem
```

Cada escrita incrementa a revisão da chave:

```bash
etcdctl put /config/app/versao "2"
etcdctl get /config/app/versao -w fields
```

Na saída, `"Version" : 2` (quantas vezes a chave foi alterada) e `"ModRevision"` maior que
`"CreateRevision"`.

### 7.3. Watch (acompanhar mudanças ao vivo)

Terminal A (fica esperando):

```bash
etcdctl watch /config/ --prefix
```

Terminal B:

```bash
etcdctl put /config/app/mensagem "alterado ao vivo"
```

O terminal A imprime na hora:

```text
PUT
/config/app/mensagem
alterado ao vivo
```

Encerre o watch com `Ctrl+C`.

### 7.4. Falha 1: o líder cai e o cluster se recupera

Descubra o líder com `bash status.sh` (suponha `etcd3`) e derrube-o de forma abrupta
(`kill` envia SIGKILL, simulando uma queda sem desligamento limpo):

```bash
docker compose kill etcd3
bash status.sh
```

```text
http://etcd1:2379        lider=false mandato(term)=3
http://etcd2:2379        lider=true  mandato(term)=3
http://etcd3:2379        INACESSIVEL
```

O que aconteceu: os seguidores deixaram de receber _heartbeats_, um deles virou candidato,
**incrementou o mandato (2 → 3)** e ganhou a votação da maioria. A escrita continua
funcionando, porque 2 de 3 nós formam quórum:

```bash
etcdctl put /config/app/versao "3"     # OK
etcdctl get /config/app/versao         # devolve "3"
```

> Linhas JSON com `"level":"warn"` e a mensagem `Failed to get the status of endpoint`
> são **esperadas** enquanto um nó está fora do ar.

### 7.5. Falha 2: perda de quórum

Derrube também um dos nós restantes (por exemplo `etcd1`), deixando só 1 de 3:

```bash
docker compose kill etcd1
etcdctl --command-timeout=5s put /config/app/versao "99"
```

```text
Error: context deadline exceeded
```

A escrita **não é aceita**: sem maioria, o etcd prefere recusar a arriscar dados
divergentes (ele privilegia consistência sobre disponibilidade). A leitura padrão
também falha, mas uma leitura **serializável** é respondida com o que o nó tem localmente:

```bash
etcdctl --command-timeout=5s get /config/app/versao      # Error: context deadline exceeded
etcdctl --consistency=s get /config/app/versao           # devolve o último valor que o nó conhece
etcdctl --command-timeout=5s endpoint health
```

O nó que sobrou aparece assim (os nós derrubados também são listados como não saudáveis,
com mensagens de conexão):

```text
http://etcd2:2379 is unhealthy: failed to commit proposal: context deadline exceeded
Error: unhealthy cluster
```

### 7.6. Recuperação

Religue os nós parados (os dados estão nos volumes):

```bash
docker compose start
bash status.sh
etcdctl put /config/app/versao "4"      # volta a funcionar assim que há quórum
```

Para provar que o nó religado se atualizou, leia **somente dele**:

```bash
docker compose run --rm -e ETCDCTL_ENDPOINTS=http://etcd1:2379 etcdctl --consistency=s get /config/app/versao
```

Deve devolver `4`: o nó recebeu do líder as escritas que perdeu enquanto estava fora.

### 7.7. Acesso de outro computador (participação da turma)

As portas `12379`, `22379` e `32379` do computador que roda o laboratório dão acesso aos
três nós. Um colega na mesma rede, **sem instalar nada além do Docker**, escreve assim
(troque `IP_DO_ANFITRIAO` pelo IP de quem roda o cluster):

```bash
docker run --rm gcr.io/etcd-development/etcd:v3.6.15 /usr/local/bin/etcdctl \
  --endpoints=http://IP_DO_ANFITRIAO:12379,http://IP_DO_ANFITRIAO:22379,http://IP_DO_ANFITRIAO:32379 \
  put /config/app/mensagem "oi do colega"
```

Se o `watch` do ato 2 estiver aberto, ele mostra a mudança do colega na hora. O firewall do
anfitrião precisa permitir essas três portas. Observação: de fora da rede Docker, use
sempre `--endpoints` explícitos; comandos como `member list` mostram nomes internos
(`etcd1:2379`) que o computador do colega não resolve.

---

## 8. Problemas comuns

| Sintoma | Causa provável | Solução |
|---|---|---|
| `port is already allocated` ou `address already in use` | Outra coisa usa a porta 12379, 22379 ou 32379 | Troque `ETCDn_CLIENT_PORT` no `.env` e rode `docker compose up -d` de novo. |
| Erro ao baixar a imagem (`gcr.io`) | Rede bloqueando o registro | No `.env`, use `ETCD_IMAGE=quay.io/coreos/etcd` (registro secundário oficial) e rode `docker compose pull`. |
| `conflicting environment variable is shadowed by corresponding command-line flag` | Foi usado `--endpoints` junto com `ETCDCTL_ENDPOINTS` | Remova `--endpoints` e troque a variável com `-e ETCDCTL_ENDPOINTS=...` (seção 5). _Erro reproduzido durante a elaboração deste tutorial._ |
| `Error: context deadline exceeded` | Sem quórum (2 ou mais nós fora) ou cluster ainda subindo | `docker compose ps`; religue os nós com `docker compose start` e aguarde alguns segundos. |
| Serviços ficam `(health: starting)` por muito tempo | O health check exige quórum; falta algum nó | Veja `docker compose logs etcd1 etcd2 etcd3`. Confirme que os três subiram. |
| Mensagens como `cluster ID mismatch` ou `has already been bootstrapped` | Volumes antigos de uma execução anterior com outro token/configuração | Apague tudo e recomece: `docker compose down -v` e depois `docker compose up -d`. |
| `the input device is not a TTY` | `docker compose run` usado em script ou com entrada redirecionada | Acrescente `-T`: `docker compose run --rm -T etcdctl ...` (o `status.sh` já faz isso). |
| Chuva de linhas JSON `"level":"warn"` | Normal enquanto um nó está fora | Ignore, ou acrescente `2>/dev/null` ao comando. |
| `status.sh: command not found` ou erro de `awk`/`sort` | Terminal sem as ferramentas do Linux (por exemplo, PowerShell) | Use WSL2 ou Git Bash. Sem isso, use `etcdctl endpoint status -w table`. |

> Ao testar do zero, acrescente aqui qualquer erro adicional que você encontrar, com a
> mensagem exata e a solução.

---

## 9. Limpeza

```bash
# Para tudo e apaga contêineres, rede e volumes (os dados do laboratório)
docker compose --profile tools down -v

# (Opcional) remove a imagem baixada
docker image rm gcr.io/etcd-development/etcd:v3.6.15

# (Opcional) remove o arquivo de variáveis local
rm .env
```

Verifique que não sobrou nada:

```bash
docker compose ps -a
docker volume ls | grep etcd
docker network ls | grep etcd
```

Os dois últimos comandos não devem mostrar nenhuma linha.

---

## 10. Referências

- Documentação oficial do etcd: <https://etcd.io/docs/v3.6/>
- Versão usada neste tutorial: <https://github.com/etcd-io/etcd/releases/tag/v3.6.15>
- Ongaro, D.; Ousterhout, J. _In Search of an Understandable Consensus Algorithm_ (o artigo do Raft): <https://raft.github.io/raft.pdf>
- Visualização interativa do Raft: <https://raft.github.io/>

# MinIO distribuído: armazenamento de objetos com 4 nós

Tutorial da disciplina de Sistemas Distribuídos e de Tempo Real. Reserva do tema: [issue #64](https://github.com/joaoepj2/sistemas-distribuidos-tempo-real/issues/64).

| | |
| --- | --- |
| **Software** | MinIO RELEASE.2026-08-04T00-00-00Z (imagem `pgsty/minio`) |
| **Problema distribuído** | Guardar arquivos em vários nós de forma que a perda de um nó não cause perda de dados |
| **Nós** | 4 nós MinIO, 1 disco cada (4 contêineres) |
| **Tempo de demonstração** | 15 minutos ([roteiro-demo.md](roteiro-demo.md)) |
| **Testado em** | 02/12/2026, Docker Desktop 4.101 (Engine 29.10.1) no macOS (Apple Silicon) |
| **Autor** | Heitor Sassioto ([@sassioto](https://github.com/sassioto)) |

---

## 1. Visão geral

### Que problema o MinIO resolve

O MinIO é um servidor de armazenamento de objetos. Ele guarda arquivos (fotos, backups, logs, vídeos) dentro de buckets e fala o mesmo protocolo do Amazon S3, então qualquer programa feito para o S3 funciona com ele.

Com um único servidor de arquivos, se o disco ou a máquina falhar, os arquivos somem ou ficam fora do ar. No modo distribuído o MinIO espalha cada arquivo por vários nós usando erasure coding: o arquivo é quebrado em partes de dados e partes de paridade, e cada parte vai para um nó diferente. Com 4 nós são 2 partes de dados e 2 de paridade, e quaisquer 2 partes bastam para remontar o arquivo.

Não existe nó principal. Qualquer um dos 4 nós recebe leitura e escrita.

### Arquitetura da demonstração

```mermaid
flowchart LR
    C[Cliente mc] -- "envia aviso.txt" --> M1

    subgraph Cluster [Rede sdtr-minio]
        M1[(minio1<br/>:9101)]
        M2[(minio2<br/>:9102)]
        M3[(minio3<br/>:9103)]
        M4[(minio4<br/>:9104)]
    end

    M1 -- "dados 1" --> M1
    M1 -- "dados 2" --> M2
    M1 -- "paridade 1" --> M3
    M1 -- "paridade 2" --> M4
```

O cliente pode falar com qualquer nó. O nó que recebe o arquivo calcula as 4 partes e manda uma para cada disco.

### Alternativas e quando não usar

| Opção | Quando faz sentido |
| --- | --- |
| MinIO distribuído (este tutorial) | Armazenamento de objetos próprio, compatível com S3, com tolerância a falha de nó |
| Amazon S3 e similares na nuvem | Não quer administrar servidores |
| Ceph (RADOS Gateway) | Precisa de objetos, blocos e sistema de arquivos no mesmo cluster. É bem mais pesado de instalar |
| SeaweedFS, Garage | Alternativas livres e leves com API S3 |
| NFS | Compartilhar uma pasta em rede local, sem tolerância a falhas |

Quando não usar: para dados que mudam o tempo todo em pedaços pequenos, como um banco de dados. Um objeto é sempre gravado inteiro, não dá para alterar só um trecho. Também não compensa em modo distribuído quando só existe uma máquina, porque todos os "nós" caem juntos.

---

## 2. Conceitos mínimos

| Termo | Significado |
| --- | --- |
| Objeto | Um arquivo mais os seus metadados, guardado e buscado pelo nome |
| Bucket | Uma "pasta raiz" que agrupa objetos. Neste tutorial o bucket se chama `turma` |
| S3 | Protocolo HTTP criado pela Amazon para armazenamento de objetos. O MinIO implementa esse protocolo |
| Erasure coding | Técnica que divide o objeto em partes de dados e partes de paridade. O objeto pode ser remontado mesmo faltando algumas partes |
| Paridade (EC:2) | Quantas partes podem ser perdidas. EC:2 em 4 discos quer dizer 2 de dados e 2 de paridade |
| Quórum | Número mínimo de discos disponíveis para uma operação. Aqui: 2 para ler, 3 para escrever |
| Heal | Processo que recria, no nó que voltou, as partes que ele perdeu enquanto estava fora |
| mc | Cliente de linha de comando do MinIO (`mc ls`, `mc cp`, `mc admin`) |

---

## 3. Pré-requisitos

| Item | Requisito |
| --- | --- |
| Sistema operacional | Linux (referência), Windows 10/11 com WSL2 ou macOS |
| Docker | Docker Engine 24+ ou Docker Desktop, com o Compose v2 (`docker compose version`) |
| Memória | Cerca de 460 MB para os 4 nós (medido: 100 a 130 MB cada, com `docker stats`) |
| Disco | Cerca de 200 MB para a imagem, mais os volumes |
| Rede | Internet só para baixar a imagem na primeira vez |

O cliente `mc` já vem dentro da imagem, então não é preciso instalar nada além do Docker.

### Portas expostas

| Contêiner | Porta na sua máquina | Porta no contêiner | Função |
| --- | --- | --- | --- |
| minio1 | 9101 | 9000 | API S3 |
| minio1 | 9201 | 9001 | Console web |
| minio2 | 9102 | 9000 | API S3 |
| minio2 | 9202 | 9001 | Console web |
| minio3 | 9103 | 9000 | API S3 |
| minio3 | 9203 | 9001 | Console web |
| minio4 | 9104 | 9000 | API S3 |
| minio4 | 9204 | 9001 | Console web |

A rede Docker usa a faixa `172.28.0.0/24`, com um IP fixo por nó (172.28.0.11 a 172.28.0.14).

---

## 4. Instalação

### Estrutura da pasta

```
tutoriais/armazenamento/minio/
├── README.md
├── docker-compose.yml
├── .env.example
├── roteiro-demo.md
└── imagens/
```

### Subir o ambiente

```bash
cd tutoriais/armazenamento/minio
cp .env.example .env
docker compose pull
docker compose up -d
```

### Verificar

```bash
docker compose ps
```

Saída esperada, depois de uns 10 segundos:

```
NAME      SERVICE   STATUS
minio1    minio1    Up 6 seconds (healthy)
minio2    minio2    Up 6 seconds (healthy)
minio3    minio3    Up 6 seconds (healthy)
minio4    minio4    Up 6 seconds (healthy)
```

![docker compose ps com os 4 nós saudáveis e mc admin info com 4 drives online](imagens/01-ambiente-saudavel.png)

Agora configure o cliente `mc` dentro do `minio1`. O apelido `lab` aponta para o próprio minio1 e o apelido `no3` aponta para o minio3 (usado depois para mostrar que qualquer nó responde):

```bash
docker exec minio1 mc alias set lab http://localhost:9000 sdtr-admin sdtr-lab-2026
docker exec minio1 mc alias set no3 http://minio3:9000 sdtr-admin sdtr-lab-2026
```

Saída esperada:

```
Added `lab` successfully.
Added `no3` successfully.
```

Confira que os 4 nós formaram um cluster só:

```bash
docker exec minio1 mc admin info lab
```

Saída esperada (final):

```
┌──────┬───────────────────────┬─────────────────────┬──────────────┐
│ Pool │ Drives Usage          │ Erasure stripe size │ Erasure sets │
│ 1st  │ 0.3% (total: 858 GiB) │ 4                   │ 1            │
└──────┴───────────────────────┴─────────────────────┴──────────────┘

4 drives online, 0 drives offline, EC:2
```

O console web fica em http://localhost:9201 (usuário `sdtr-admin`, senha `sdtr-lab-2026`).

### Reiniciar do zero

```bash
docker compose down -v && docker compose up -d
```

O `-v` apaga os volumes, ou seja, todos os buckets e objetos. Os apelidos do `mc` também somem e precisam ser criados de novo.

---

## 5. Configuração

### `.env.example`

```ini
MINIO_IMAGE=pgsty/minio:RELEASE.2026-08-04T00-00-00Z
MINIO_ROOT_USER=sdtr-admin
MINIO_ROOT_PASSWORD=sdtr-lab-2026
```

- `MINIO_IMAGE`: versão fixa. As imagens oficiais `minio/minio` e `quay.io/minio/minio` não estão mais disponíveis para download público, por isso o tutorial usa a imagem da comunidade `pgsty/minio`, que é compilada do mesmo código-fonte e tem versão para amd64 e arm64.
- `MINIO_ROOT_USER` e `MINIO_ROOT_PASSWORD`: administrador do cluster. Precisam ser iguais nos 4 nós, senão eles não se aceitam. A senha precisa ter pelo menos 8 caracteres.

### `docker-compose.yml`

A parte comum aos 4 nós fica em uma âncora YAML:

```yaml
x-minio-node: &minio-node
  image: ${MINIO_IMAGE}
  restart: unless-stopped
  command: server --console-address ":9001" http://minio{1...4}/data
```

- `http://minio{1...4}/data`: é a configuração principal. O MinIO expande `{1...4}` para minio1, minio2, minio3 e minio4. Todos os nós recebem a mesma lista, e é por ela que cada um sabe quem são os outros. Com 4 discos ele escolhe sozinho a paridade EC:2. Para usar mais nós é preciso mudar esse intervalo e criar os serviços correspondentes.
- `--console-address ":9001"`: fixa a porta do console web. Sem isso a porta é sorteada a cada subida.
- `restart: unless-stopped`: o nó volta sozinho se travar, mas fica parado quando usamos `docker stop` na demonstração.

O healthcheck usa um endereço que o próprio MinIO oferece:

```yaml
healthcheck:
  test: ["CMD", "curl", "-fs", "http://localhost:9000/minio/health/live"]
```

Cada nó tem suas portas, seu volume e um IP fixo:

```yaml
minio1:
  ports: ["9101:9000", "9201:9001"]
  volumes: [dados-minio1:/data]
  networks:
    sdtr-minio:
      ipv4_address: 172.28.0.11
```

- `ports`: uma porta por nó na máquina, para poder acessar cada um separadamente. Se alguma já estiver em uso, troque o número da esquerda.
- `volumes`: o disco do nó. É um volume nomeado, então os dados continuam lá depois de um `docker stop`.
- `ipv4_address`: sem IP fixo, o Docker pode trocar os IPs entre os contêineres quando eles são religados em outra ordem. O MinIO continua usando o IP antigo, fala com o nó errado e os arquivos ficam ilegíveis (ver seção 8). Se a faixa `172.28.0.0/24` já estiver em uso na sua máquina, troque a `subnet` e os quatro endereços.

---

## 6. Demonstração

O roteiro completo, com tempos, saídas esperadas e plano B, está em [roteiro-demo.md](roteiro-demo.md). Resumo:

| Ato | Tempo | O que acontece |
| --- | --- | --- |
| Subir | 3 min | `docker compose up -d`, `ps` com os 4 nós saudáveis e `mc admin info` |
| Funcionar | 7 min | Criar bucket, enviar arquivo por um nó, ler por outro, ver as partes em cada disco, colegas enviando arquivos |
| Falhar | 5 min | Derrubar 1 nó (tudo funciona), derrubar o 2º (só leitura), religar e curar |

### Comandos principais

```bash
# criar o bucket
docker exec minio1 mc mb lab/turma

# criar um arquivo e enviar pelo minio1
docker exec minio1 sh -c 'echo "ola, sistemas distribuidos" > /tmp/aviso.txt && mc cp /tmp/aviso.txt lab/turma/'

# ler o mesmo arquivo pelo minio3
docker exec minio1 mc cat no3/turma/aviso.txt
```

Saída esperada do último comando:

```
ola, sistemas distribuidos
```

Para ver que cada nó guardou uma parte do arquivo:

```bash
for n in 1 2 3 4; do docker exec minio$n ls /data/turma/; done
```

Saída esperada: `aviso.txt` aparece quatro vezes, uma por nó.

### Participação da turma

Os colegas acessam pela rede da sala usando o IP do notebook de quem apresenta (`ip addr` no Linux, `ipconfig` no Windows, `ipconfig getifaddr en0` no macOS).

Pelo navegador: abrir `http://<IP>:9201`, entrar com `sdtr-admin` / `sdtr-lab-2026`, abrir o bucket `turma` e enviar um arquivo.

Pelo terminal, com Docker:

```bash
docker run --rm --entrypoint sh pgsty/minio:RELEASE.2026-08-04T00-00-00Z -c \
  'mc alias set sala http://<IP>:9101 sdtr-admin sdtr-lab-2026 && echo "presente" | mc pipe sala/turma/<nome>.txt && mc ls sala/turma'
```

Depois, quem apresenta lista o bucket e mostra os arquivos dos colegas:

```bash
docker exec minio1 mc ls lab/turma
```

---

## 7. Verificação e teste de falhas

### Verificar o cluster

```bash
docker exec minio1 mc admin info lab | tail -1
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:9101/minio/health/cluster
```

Saída esperada:

```
4 drives online, 0 drives offline, EC:2
200
```

O endereço `/minio/health/cluster` responde 200 quando o cluster aceita escrita e 503 quando não há quórum.

### Teste de falha 1: derrubar um nó

```bash
docker stop minio4
docker exec minio1 mc cat lab/turma/aviso.txt
docker exec minio1 sh -c 'echo "gravado com o minio4 fora" > /tmp/falha.txt && mc cp /tmp/falha.txt lab/turma/'
docker exec minio1 mc admin info lab | tail -1
```

Resultado obtido no teste:

```
ola, sistemas distribuidos
`/tmp/falha.txt` -> `lab/turma/falha.txt`
1 node offline, 3 drives online, 1 drive offline, EC:2
```

Com 3 de 4 nós a leitura e a escrita continuam funcionando. O arquivo novo foi gravado só em 3 discos.

### Teste de falha 2: derrubar o segundo nó

```bash
docker stop minio3
docker exec minio1 mc cat lab/turma/aviso.txt
docker exec minio1 sh -c 'timeout 15 mc cp /tmp/falha.txt lab/turma/sem-quorum.txt; echo "codigo de saida: $?"'
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:9101/minio/health/cluster
```

Resultado obtido no teste:

```
ola, sistemas distribuidos
`/tmp/falha.txt` -> `lab/turma/sem-quorum.txt`
codigo de saida: 124
503
```

A leitura ainda funciona, porque 2 partes bastam para remontar o arquivo. A escrita não. Nos testes ela falhou de dois jeitos: ou o `mc` fica tentando até o `timeout` encerrar (código 124), ou ele desiste antes com `Failed to copy ... Resource requested is unwritable` (código 1). Nos dois casos o arquivo não é gravado e o health check passa a responder 503.

![Escrita recusada com dois nós fora e health check respondendo 503](imagens/02-falha-dois-nos.png)

 O MinIO exige 3 discos para escrever. Se aceitasse escrita com 2, os outros 2 nós poderiam estar aceitando escritas diferentes ao mesmo tempo e o cluster ficaria com duas versões do mesmo arquivo.

Com um terceiro nó fora (`docker stop minio2`) nem a leitura funciona:

```
mc: <ERROR> Unable to read from `lab/turma/aviso.txt`. Resource requested is unwritable, please reduce your request rate.
```

| Nós de pé | Leitura | Escrita |
| --- | --- | --- |
| 4 | sim | sim |
| 3 | sim | sim |
| 2 | sim | não |
| 1 | não | não |

### Teste de falha 3: os nós voltam (heal)

```bash
docker start minio2 minio3 minio4
docker exec minio1 mc admin info lab | tail -1
```

Em poucos segundos a saída volta a ser `4 drives online, 0 drives offline, EC:2`.

O `falha.txt` foi gravado enquanto o minio4 estava parado, então o disco dele não tem esse arquivo:

```bash
for n in 1 2 3 4; do printf "minio$n: "; docker exec minio$n ls /data/turma/ | tr '\n' ' '; echo; done
```

```
minio1: aviso.txt falha.txt
minio2: aviso.txt falha.txt
minio3: aviso.txt falha.txt
minio4: aviso.txt
```

O heal recria a parte que falta:

```bash
docker exec minio1 mc admin heal -r lab/turma
```

Resultado obtido no teste (segunda execução, ver seção 8):

```
[Green  ->  Green] turma/aviso.txt
[Yellow ->  Green] turma/falha.txt
Healed: 1/2 objects; 53 B in 1s
```

![minio4 sem o falha.txt, heal de Yellow para Green e o arquivo nos 4 nós](imagens/03-heal.png)

Repetindo o `ls` nos quatro nós, o `falha.txt` aparece também no minio4. O MinIO faz esse heal sozinho em segundo plano; o comando só adianta o processo para caber na demonstração.

---

## 8. Problemas comuns

Erros que apareceram de verdade enquanto o ambiente era montado e testado.

| Sintoma | Causa | Correção |
| --- | --- | --- |
| `pull access denied for minio/minio, repository does not exist` | As imagens oficiais do MinIO não são mais distribuídas publicamente | Usar a imagem da comunidade `pgsty/minio` com tag fixa (já está no `.env.example`) |
| Depois de religar os nós, `mc cat` responde `Resource requested is unreadable` e o log mostra `drive ID mismatch` | O Docker trocou os IPs dos contêineres na religada e o MinIO continuou usando os IPs antigos | IP fixo por nó no `docker-compose.yml` (`ipv4_address`). Sem IP fixo o cluster levou 28 s para voltar e um arquivo ficou ilegível; com IP fixo voltou em 2 s |
| `mc admin heal` mostra `Yellow -> Yellow` ou `Red -> Red` e `Healed: 0/2` logo depois de religar um nó | O nó que voltou ainda está terminando de iniciar | Esperar uns 10 segundos e rodar o comando de novo |
| O primeiro `mc cat` depois de um `docker stop` demora cerca de 10 segundos | O nó que recebeu o pedido ainda tenta falar com o nó parado antes de desistir dele | Só esperar. Os comandos seguintes voltam a ser imediatos |
| `mc admin info` continua mostrando `2 nodes offline` por alguns segundos depois do `docker start` | Os nós demoram um pouco para se reconectar | Repetir o comando |
| Escrita com 2 nós fora às vezes fica travada sem mensagem de erro | Sem quórum de escrita o `mc` fica tentando de novo | Usar `timeout 15` na frente do comando, como na seção 7 |
| `git add` recusa o `.env.example` (`paths are ignored by one of your .gitignore files`) | O `.gitignore` do repositório ignora `.env.*` fora da raiz | `git add -f tutoriais/armazenamento/minio/.env.example` |

Outros erros que podem aparecer em outra máquina (não aconteceram no teste):

| Sintoma | Causa | Correção |
| --- | --- | --- |
| O `mc` não reconhece o apelido `lab` depois de `docker compose down -v` | Os apelidos do `mc` ficam dentro do contêiner e somem com ele | Rodar de novo os dois `mc alias set` da seção 4 |
| `bind: address already in use` | Outra aplicação usa uma das portas 9101 a 9104 ou 9201 a 9204 | Trocar a porta da esquerda em `ports:` |
| `Pool overlaps with other one on this address space` ao subir | Já existe uma rede Docker na faixa 172.28.0.0/24 | Trocar a `subnet` e os `ipv4_address` no `docker-compose.yml` |

### Diferenças por sistema operacional

- Windows: usar o Docker Desktop com WSL2 e rodar os comandos no terminal do WSL ou no Git Bash. O laço `for n in 1 2 3 4` não funciona no PowerShell.
- macOS: testado em Apple Silicon. A imagem tem versão arm64, não precisa de emulação.

---

## 9. Limpeza

```bash
docker compose down -v
docker image rm pgsty/minio:RELEASE.2026-08-04T00-00-00Z

docker ps -a --filter name=minio
docker volume ls --filter name=sdtr-minio
docker network ls --filter name=sdtr-minio
```

O `down -v` remove contêineres, rede e volumes. O `image rm` é opcional e libera cerca de 200 MB. As três últimas listas devem voltar só com o cabeçalho.

---

## 10. Referências

Consultadas em dezembro de 2026. A documentação em docs.min.io hoje descreve o AIStor, sucessor comercial do MinIO; os conceitos de erasure coding, quórum e heal são os mesmos da versão usada aqui.

- Código-fonte do MinIO: https://github.com/minio/minio
- Imagem da comunidade usada no tutorial (RELEASE.2026-08-04T00-00-00Z): https://hub.docker.com/r/pgsty/minio
- Erasure coding: https://docs.min.io/aistor/operations/core-concepts/erasure-coding/
- Healing: https://docs.min.io/aistor/operations/core-concepts/healing/
- Cliente `mc`: https://docs.min.io/aistor/reference/cli/
- API do Amazon S3: https://docs.aws.amazon.com/AmazonS3/latest/API/Welcome.html

### Para ir além

- Colocar um balanceador (Nginx ou HAProxy) na frente dos 4 nós, para o cliente usar um endereço só.
- Usar mais discos por nó e mudar a paridade com `MINIO_STORAGE_CLASS_STANDARD`.
- Versionamento de objetos e replicação entre dois clusters.

---

> Fechamento da demonstração: o MinIO consegue perder metade dos nós sem perder nenhum arquivo, mas para de aceitar escrita antes disso. É uma escolha de consistência em vez de disponibilidade: ele prefere recusar a escrita a correr o risco de ficar com duas versões do mesmo dado.

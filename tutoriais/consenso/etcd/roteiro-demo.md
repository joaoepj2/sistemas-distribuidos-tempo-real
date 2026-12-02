# Roteiro da demonstração: etcd com Raft (15 min + perguntas)

Tempo total: **3 min** subindo · **7 min** funcionando com a turma · **5 min** provocando falha.
Os comandos e as saídas foram ensaiados com o etcd v3.6.15. IDs e tempos variam.

## Antes da aula

**Na véspera**
- [ ] Rodar o tutorial inteiro do zero uma vez (`docker compose down -v` antes).
- [ ] `docker compose pull` para a imagem já estar no computador (a rede da sala pode falhar).
- [ ] Gravar o ensaio como plano B (por exemplo com `asciinema rec` ou gravação de tela).
- [ ] Descobrir o IP do seu computador na rede da sala (`ip addr` no Linux, `ipconfig` no Windows) e liberar as portas 12379, 22379 e 32379 no firewall.
- [ ] Combinar com **um colega voluntário** que tenha o Docker instalado.

**Na hora (5 min antes)**
- [ ] Ambiente limpo: `docker compose down -v`.
- [ ] Três janelas de terminal na pasta `tutoriais/consenso/etcd`, fonte grande:
  - **T1** acompanha mudanças (`watch`);
  - **T2** executa os comandos;
  - **T3** (opcional) mostra `docker compose logs -f`.
- [ ] Em T1 e T2: `alias etcdctl='docker compose run --rm etcdctl'`.
- [ ] Deixar o comando do colega escrito num arquivo de texto para ele copiar (seção 7.7 do README), com o seu IP já preenchido.

---

## Ato 1: Subir (0:00 a 3:00)

**Fala de abertura (30 s):** "O etcd guarda dados pequenos e importantes, como configuração
e quem é o líder, de forma que várias máquinas concordem, mesmo se algumas caírem. Ele
faz isso com um algoritmo de consenso chamado Raft. Hoje vamos subir três nós, usar, e depois
derrubar."

| Tempo | Comando | O que mostrar |
|---|---|---|
| 0:30 | `docker compose up -d` | Três serviços criados. |
| 1:15 | `docker compose ps` | Esperar `(healthy)` nos três. Se ainda estiver `starting`, aproveite para explicar o quórum (abaixo). |
| 2:00 | `bash status.sh` | Um único `lider=true`. Anote qual é (exemplo: `etcd3`) e o mandato. |

**Explique enquanto sobe:** "Com 3 nós, o quórum é 2: a maioria. Um nó sozinho nunca decide.
Por isso o health check só passa quando os nós se encontram."

**Saída esperada (`bash status.sh`)**
```text
http://etcd1:2379        lider=false mandato(term)=2
http://etcd2:2379        lider=false mandato(term)=2
http://etcd3:2379        lider=true  mandato(term)=2
```

---

## Ato 2: Funcionar (3:00 a 10:00)

### 3:00 Gravar e ler (1 min)
```bash
etcdctl put /config/app/mensagem "ola turma"
etcdctl get /config/app/mensagem
```
Saída: `OK`, depois a chave e o valor. **Fala:** "Esse `put` foi para o líder, que só
confirmou depois que a maioria gravou."

### 4:00 Ler de outro nó (1 min)
```bash
docker compose run --rm -e ETCDCTL_ENDPOINTS=http://etcd2:2379 etcdctl get /config/app/mensagem
```
**Fala:** "Perguntei direto ao `etcd2` e o dado já está lá: foi replicado."

### 5:00 Watch (1 min)
- **T1:** `etcdctl watch /config/ --prefix` (fica esperando).
- **T2:** `etcdctl put /config/app/mensagem "alterado ao vivo"`
- T1 imprime `PUT`, a chave e o novo valor, na hora.

**Fala:** "É assim que uma aplicação descobre que a configuração mudou sem ficar
consultando o tempo todo."

### 6:00 Participação da turma (3 min)
O colega voluntário roda no notebook dele (T1 continua aberto no seu):
```bash
docker run --rm gcr.io/etcd-development/etcd:v3.6.15 /usr/local/bin/etcdctl \
  --endpoints=http://SEU_IP:12379,http://SEU_IP:22379,http://SEU_IP:32379 \
  put /config/app/mensagem "oi do colega"
```
T1 mostra a mudança vinda de outra máquina. Peça que mais uma ou duas pessoas escrevam.

> **Plano B se a rede da sala bloquear:** o colega digita o mesmo comando em um segundo terminal
> do **seu** computador, usando `--endpoints=http://127.0.0.1:12379,...`.

### 9:00 (opcional, só se sobrar tempo) Lease com TTL (1 min)
```bash
etcdctl lease grant 15
```
Copie o ID retornado (algo como `lease 694d... granted with TTL(15s)`):
```bash
etcdctl put /servicos/api/no1 "10.0.0.1:8080" --lease=<ID_COPIADO>
etcdctl get /servicos/ --prefix
```
Espere 15 s e repita o `get`: a chave sumiu sozinha. **Fala:** "É o jeito de um serviço
mostrar que está vivo: quando ele para de renovar, a chave expira."

---

## Ato 3: Falhar (10:00 a 15:00)

### 10:00 Derrubar o líder (2 min)
```bash
bash status.sh                 # confirme quem é o líder (exemplo: etcd3)
docker compose kill etcd3   # queda abrupta, sem desligar com educação
bash status.sh                 # leva uns 3 s, é o tempo de espera por quem caiu
```

**Saída esperada**
```text
http://etcd1:2379        lider=false mandato(term)=3
http://etcd2:2379        lider=true  mandato(term)=3
http://etcd3:2379        INACESSIVEL
```
**Fala:** "O líder sumiu. Em cerca de um a dois segundos os seguidores perceberam que
pararam de receber _heartbeats_, um deles pediu votos, ganhou a maioria e virou líder. Reparem
que o **mandato subiu de 2 para 3**."

### 12:00 Continua funcionando com 2 de 3 (1 min)
```bash
etcdctl put /config/app/versao "3"
etcdctl get /config/app/versao
```
**Fala:** "Perdemos um nó e nada mudou para quem usa. É a tolerância a falhas: 3 nós
aguentam 1 falha." (Peça ao colega para escrever de novo, se der tempo.)

### 13:00 Perder o quórum (1,5 min)
```bash
docker compose kill etcd1
etcdctl --command-timeout=5s put /config/app/versao "99"
```
Aguarde ~5 s. Saída: `Error: context deadline exceeded`.

Agora o contraste:
```bash
etcdctl --consistency=s get /config/app/versao
```
Responde com o último valor que o nó conhece (`3`).

**Fala:** "Sobrou 1 de 3, não há maioria. O etcd **recusa** a escrita em vez de arriscar
que dois pedaços do sistema aceitem valores diferentes. Ele escolhe consistência, não
disponibilidade. A leitura serializável responde com o que tem, mas pode estar defasada."

### 14:30 Recuperar (30 s)
```bash
docker compose start
bash status.sh
etcdctl put /config/app/versao "4"
```
Os três voltam, o cluster volta a aceitar escrita.

---

## Fechamento (15:00)

**Fala final (20 s):** "O que vimos é o núcleo de sistemas distribuídos: replicação,
eleição de líder e consenso por maioria. Isso é o que permite ao Kubernetes continuar de pé
quando uma máquina de controle cai. E o preço é claro: sem maioria, o sistema para de
aceitar escrita. Consistência tem custo de disponibilidade."

**Limpeza ao final:** `docker compose --profile tools down -v`.

---

## Perguntas que podem aparecer

| Pergunta | Resposta curta |
|---|---|
| Por que 3 nós e não 2? | Com 2, o quórum é 2: qualquer falha para o cluster. Com 3, tolera 1 falha. Com 5, tolera 2. |
| E se os dois lados de uma partição de rede acharem que são o líder? | Só o lado com a maioria consegue eleger líder e confirmar escritas. O outro lado fica sem quórum e recusa escritas. |
| O dado se perde se todos os nós caírem? | Não: o log Raft e os dados ficam em disco (volume). Ao religar, o cluster volta com o que foi confirmado. |
| Qual a diferença para o Redis? | A replicação do Redis é assíncrona e não garante que uma escrita confirmada sobreviva à queda do primário. O etcd só confirma depois da maioria. |
| Por que o `etcdctl get` falhou sem quórum se o dado está no nó? | A leitura padrão passa pelo consenso para garantir que o dado é o mais recente. `--consistency=s` abre mão disso. |

## Plano B (se algo der errado)

1. **Imagem não baixa / Docker falha:** exibir a gravação do ensaio e narrar por cima.
2. **Cluster não fica saudável:** `docker compose down -v && docker compose up -d` (leva ~20 s). Enquanto isso, explique Raft no quadro.
3. **Colega não consegue conectar:** executar o comando dele no seu computador (veja o aviso do Ato 2).
4. **Tempo estourou:** pule o lease e a participação da turma; mantenha o Ato 3, que é o ponto central.

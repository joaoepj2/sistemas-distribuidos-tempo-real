# Roteiro da demonstração: MinIO distribuído (15 min + 5 de perguntas)

Tutorial completo: [README.md](README.md)

## Antes da aula (plano B)

- [ ] `docker compose pull` feito em casa, para não depender da rede da sala
- [ ] `cp .env.example .env` feito
- [ ] Ensaio completo com `docker compose down -v && docker compose up -d`
- [ ] Ambiente já iniciado em uma segunda janela de terminal
- [ ] Gravação da demonstração inteira (vídeo ou `asciinema rec`) para o pior caso
- [ ] IP do notebook anotado no quadro para os colegas
- [ ] Terminal aberto na pasta `tutoriais/armazenamento/minio`, com fonte grande

---

## Ato 1: Subir (3 min), de 0:00 a 3:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 0:00 | "MinIO guarda arquivos em vários nós. O que acontece se um nó cair?" | (mostrar o diagrama do README) | |
| 0:45 | Subir o ambiente | `docker compose up -d` | 4 linhas `Started` |
| 1:15 | Conferir a saúde | `docker compose ps` | 4 contêineres `(healthy)` |
| 1:45 | Configurar o cliente | `docker exec minio1 mc alias set lab http://localhost:9000 sdtr-admin sdtr-lab-2026` e `docker exec minio1 mc alias set no3 http://minio3:9000 sdtr-admin sdtr-lab-2026` | `Added lab successfully.` e `Added no3 successfully.` |
| 2:15 | "Os 4 nós viraram um cluster só" | `docker exec minio1 mc admin info lab` | `4 drives online, 0 drives offline, EC:2` |

**Plano B:** se o `up` demorar mais de 1 minuto, ir para a janela com o ambiente já iniciado e mostrar só `docker compose ps`.

---

## Ato 2: Funcionar (7 min), de 3:00 a 10:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 3:00 | Criar o bucket | `docker exec minio1 mc mb lab/turma` | `Bucket created successfully lab/turma.` |
| 3:30 | Enviar um arquivo pelo minio1 | `docker exec minio1 sh -c 'echo "ola, sistemas distribuidos" > /tmp/aviso.txt && mc cp /tmp/aviso.txt lab/turma/'` | `/tmp/aviso.txt -> lab/turma/aviso.txt` |
| 4:15 | Ler pelo minio3: "qualquer nó responde" | `docker exec minio1 mc cat no3/turma/aviso.txt` | `ola, sistemas distribuidos` |
| 5:00 | "Cada nó guardou uma parte do arquivo" | `for n in 1 2 3 4; do docker exec minio$n ls /data/turma/; done` | `aviso.txt` quatro vezes |
| 5:45 | Explicar EC:2: 2 partes de dados e 2 de paridade, 2 partes quaisquer remontam o arquivo | (mostrar o diagrama) | |
| 6:30 | **Turma participa:** cada colega envia um arquivo pelo navegador ou pelo terminal | Navegador: `http://<IP>:9201`, login `sdtr-admin` / `sdtr-lab-2026`, bucket `turma`, Upload. Terminal: comando da seção 6 do README | arquivo aparece no bucket |
| 9:00 | Listar o que os colegas enviaram | `docker exec minio1 mc ls lab/turma` | `aviso.txt` e os arquivos dos colegas |

**Plano B da participação:** se a rede da sala bloquear o acesso entre notebooks, pedir a um colega que dite o nome e criar o arquivo com `docker exec minio1 sh -c 'echo presente | mc pipe lab/turma/<nome>.txt'`.

---

## Ato 3: Falhar (5 min), de 10:00 a 15:00

| Tempo | Fala / ação | Comando | Saída esperada |
| --- | --- | --- | --- |
| 10:00 | **Derrubar um nó** | `docker stop minio4` | `minio4` |
| 10:15 | "Ainda dá para ler" (o primeiro comando depois de um `stop` demora uns 10 s) | `docker exec minio1 mc cat lab/turma/aviso.txt` | `ola, sistemas distribuidos` |
| 10:40 | "E para escrever" | `docker exec minio1 sh -c 'echo "gravado com o minio4 fora" > /tmp/falha.txt && mc cp /tmp/falha.txt lab/turma/'` | `/tmp/falha.txt -> lab/turma/falha.txt` |
| 11:10 | **Derrubar o segundo nó** | `docker stop minio3` | `minio3` |
| 11:25 | "Leitura continua: 2 partes bastam" | `docker exec minio1 mc cat lab/turma/aviso.txt` | `ola, sistemas distribuidos` |
| 11:45 | "Escrita não: precisa de 3 nós" | `docker exec minio1 sh -c 'timeout 15 mc cp /tmp/falha.txt lab/turma/sem-quorum.txt; echo "codigo de saida: $?"'` | `codigo de saida: 124` depois de 15 s, ou `Failed to copy` e `codigo de saida: 1` |
| 12:10 | Enquanto espera: explicar por que ele recusa a escrita (evitar duas versões do mesmo arquivo) | `curl -s -o /dev/null -w '%{http_code}\n' http://localhost:9101/minio/health/cluster` | `503` |
| 12:40 | Religar os nós, esperar 10 s e conferir | `docker start minio3 minio4` e depois `docker exec minio1 mc admin info lab \| tail -1` | `4 drives online, 0 drives offline, EC:2` (se ainda mostrar `nodes offline`, repetir) |
| 13:10 | "O minio4 não tem o arquivo gravado enquanto estava fora" | `for n in 1 2 3 4; do printf "minio$n: "; docker exec minio$n ls /data/turma/ \| tr '\n' ' '; echo; done` | `falha.txt` aparece em minio1, 2 e 3, não no minio4 |
| 13:40 | Curar | `docker exec minio1 mc admin heal -r lab/turma` | `[Yellow -> Green] turma/falha.txt` e `Healed: 1/N objects` |
| 14:10 | Conferir | repetir o `for` das 13:10 | `falha.txt` nos 4 nós |
| 14:30 | **Fechamento** (frase abaixo) | | |

**Fechamento obrigatório (dizer em voz alta):**

> "O MinIO consegue perder metade dos nós sem perder nenhum arquivo, mas para de aceitar escrita antes disso. É uma escolha de consistência em vez de disponibilidade: ele prefere recusar a escrita a ficar com duas versões do mesmo dado."

**Plano B do ato 3:** se o heal mostrar `Yellow -> Yellow` ou `Red -> Red`, esperar 5 segundos e rodar de novo. Se algum comando travar ou o cluster não voltar em 30 segundos, mostrar a gravação a partir do momento da queda.

---

## Depois da aula

```bash
docker compose down -v
```

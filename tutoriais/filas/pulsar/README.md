# Apache Pulsar na biblioteca universitária

Luiz Gustavo Moreira Lima · [@Luiz-git42](https://github.com/Luiz-git42) · Sistemas Distribuídos e de Tempo Real

## 1. Visão geral

Uma biblioteca recebe livros mesmo quando os postos de triagem estão desligados. O balcão publica cada devolução no Apache Pulsar e mostra um recibo. Dois postos compartilham o trabalho. A pergunta para a turma é simples: se um posto cair com o livro em mãos, como provar que o outro recebeu a mesma devolução?

![Balcão, tópico persistente e dois postos de triagem](imagens/arquitetura.png)

O Pulsar atende serviços que precisam trocar eventos de forma assíncrona e guardar a posição de cada assinatura. RabbitMQ também oferece filas com confirmação. Para um cadastro simples, atualizado por uma única aplicação e consultado imediatamente, uma API com banco relacional exige menos infraestrutura.

## 2. Conceitos mínimos

| Termo | O que observar |
| --- | --- |
| Produtor | O balcão envia o título e aguarda o recibo do broker. |
| Broker | Recebe publicações e entrega os registros aos consumidores. |
| Tópico persistente | O endereço `persistent://public/default/devolucoes` identifica o histórico de devoluções. |
| Assinatura durável | A assinatura `triagem` mantém a posição de consumo quando todos os postos saem. |
| Shared | A e B dividem a assinatura. Uma entrega vai para um deles e a reentrega pode ir para outro. A ordem global entre os postos pode variar. |
| Message ID | Identificador atribuído ao registro. Compare o ID do recibo com o que aparece nos logs. |
| ACK | Confirmação individual enviada pelo posto após o processamento. |
| Backlog | Quantidade de mensagens pendentes da assinatura. Aqui aparece como `pendentes`. |

## 3. Pré-requisitos

Linux com Docker Engine e Compose v2, ou Docker Desktop em execução com contêineres Linux no Windows/macOS. Como margem de laboratório, reserve 2 CPUs, 4 GB de RAM para o Docker e 4 GB livres em disco. A JVM tem limites de 512 MiB de heap e 512 MiB de memória direta, além do consumo nativo e dos clientes. Versões fixadas no Compose: Pulsar 4.0.6 e Node.js 22.14.0. Precisa de internet para baixar as duas imagens na primeira vez.

| TCP | Acesso | Finalidade |
| --- | --- | --- |
| 18080 → 8088 | Rede do notebook → balcão | Formulário da turma. |
| 8080 | Interna, no serviço pulsar | WebSocket de publicação/consumo e HTTP administrativo. |
| 6650 | Interna, no serviço pulsar | Protocolo binário do Pulsar, usado pelo serviço WebSocket para falar com o broker. |

Abra os terminais em **tutoriais/filas/pulsar**. Rode `docker version` e `docker compose config --services`. Espere uma seção Server e os nomes pulsar, balcao, posto-a e posto-b.

## 4. Instalação

```sh
docker compose up -d
docker compose ps
docker compose logs --tail=6 posto-a posto-b
docker compose exec balcao node lab.mjs estado
```

A primeira subida pode levar alguns minutos. Espere `healthy` no broker, `PRONTO` em cada posto e `assinatura=triagem postos=2 pendentes=0` no laboratório vazio. O tópico e a assinatura são criados na primeira conexão dos postos.

## 5. Configuração

- O [Compose](docker-compose.yml) cria a rede privada `biblioteca` e o volume nomeado `acervo`. A opção `--advertised-address pulsar` anuncia o nome resolvido nessa rede. O modo standalone reúne metadados, broker e armazenamento em um serviço. Usamos dois consumidores independentes. Durante uma queda do broker único a publicação fica indisponível.
- Em [lab.mjs](lab.mjs), a URL do consumidor seleciona `subscriptionType=Shared`, a mesma assinatura para A e B e uma posição inicial `Earliest` para uma assinatura nova. O produtor envia o conteúdo em Base64 conforme a API WebSocket. O consumidor devolve o ID no ACK. A pausa do teste é explícita e só se aplica ao posto A.
- O [.env.example](.env.example) permite escolher outra porta do balcão. Para usar a 18081, copie o arquivo para `.env`, mude `PORTA_BALCAO` e rode `docker compose up -d`. Os clientes usam a rede de laboratório sem credenciais. A configuração padrão funciona sem copiar o arquivo.

Rode `docker compose config --quiet` e `docker compose port balcao 8088`. Espere saída vazia no primeiro comando e a porta publicada no segundo.

## 6. Demonstração

1. Em um segundo terminal, rode `docker compose logs -f --tail=8 posto-a posto-b`.
2. No navegador do apresentador, abra **http://localhost:18080**. Um colega no mesmo Wi-Fi pode acessar `http://IP-DO-NOTEBOOK:18080`. No Windows, encontre o IPv4 da placa Wi-Fi com `ipconfig`. Se a rede bloquear o acesso entre aparelhos, entregue o teclado ao colega.
3. Peça que escolha um título, registre a devolução e leia o ID do recibo. O mesmo ID aparece depois de `RECEBIDO` e `ACK_ENVIADO` em um dos postos. O estado deve voltar a `pendentes=0`.

O equivalente pelo terminal é `docker compose exec balcao node lab.mjs enviar "Geografia do Brasil"`. O [roteiro cronometrado](roteiro-demo.md) organiza participação, falhas e perguntas.

## 7. Verificação e teste de falhas

Comece com os dois postos prontos e zero pendências. Suspenda novos envios da turma para a contagem ficar fácil de conferir.

```sh
docker compose stop posto-b
docker compose exec balcao node lab.mjs estado
docker compose exec balcao node lab.mjs enviar "Atlas do campus" --pausar
docker compose logs --tail=8 posto-a
```

Espere `postos=1` antes de enviar. Anote o ID da linha `AGUARDANDO_ACK`. Nesse ponto A recebeu o evento e deixou a confirmação pendente. Interrompa o processo e publique outro livro enquanto os dois postos estão parados.

```sh
docker compose kill -s SIGKILL posto-a
docker compose exec balcao node lab.mjs enviar "Contos da cidade"
docker compose exec balcao node lab.mjs estado
docker compose restart pulsar
```

Antes do reinício, espere `postos=0 pendentes=2`. Espere o broker voltar a `healthy` em `docker compose ps` e consulte de novo:

```sh
docker compose exec balcao node lab.mjs estado
docker compose start posto-b
docker compose logs --tail=14 posto-b
docker compose exec balcao node lab.mjs estado
docker compose start posto-a
```

Os dois livros permanecem pendentes depois do reinício. Quando B retorna, procure o **mesmo ID do Atlas** em `ACK_ENVIADO posto=B`. Repita os logs e a consulta até `pendentes=0`. Isso demonstra reentrega e persistência. Se um posto atualizar um banco antes de cair e antes do ACK, a aplicação poderá receber de novo o evento e deve reconhecer o ID já aplicado.

**Resultado do ensaio em Linux.** Com Apache Pulsar 4.0.6 e Node.js 24.22.0, o Atlas recebeu o ID `CAMQATAA`. O posto A caiu antes de confirmar. As duas devoluções continuaram pendentes após o reinício do broker, e B confirmou o mesmo ID. A contagem final foi zero. O ensaio executou os processos diretamente no Linux. A configuração do Compose passou em `docker compose config --quiet`; a execução em contêineres e a revisão por um colega ainda estão pendentes. [Ver a gravação offline](imagens/replay.html) · [Baixar a sessão original](imagens/ensaio.cast).

## 8. Problemas comuns

| Sintoma | Diagnóstico e correção |
| --- | --- |
| O BookKeeper registra falha de rota e o broker não consegue gravar | Confira se o endereço anunciado é acessível. No ensaio local foi necessário anunciar 127.0.0.1 e habilitar loopback no BookKeeper. No Compose, o endereço anunciado é o nome interno `pulsar`. |
| A consulta ainda não encontra a assinatura | Verifique `docker compose logs posto-a posto-b`. Espere o primeiro `PRONTO` e repita `estado`. |
| O mesmo Atlas volta a parar em A | A também estava ligada ao iniciar a recuperação. Pare A, deixe apenas B ligado e confira o mesmo ID nos logs de B. |
| Falha de conexão durante o reinício | O laboratório tem um broker. Aguarde `healthy` e repita a consulta. Após publicar, confira se obteve o recibo antes de repetir o envio. |
| O formulário rejeita o título vazio | Preencha um título de 1 a 100 caracteres. O servidor valida também os pedidos enviados diretamente por HTTP. |
| Outro programa ocupa a porta do balcão | Mude `PORTA_BALCAO` conforme a seção 5 e confira a porta com `docker compose port balcao 8088`. |

## 9. Limpeza

`docker compose down` desmonta o ambiente e conserva os dados. Para apagar os livros e a posição da assinatura **deste laboratório**, execute:

```sh
docker compose down --volumes --remove-orphans
docker compose ps -a -q
docker volume ls -q --filter label=com.docker.compose.project=biblioteca-pulsar
docker network ls -q --filter label=com.docker.compose.project=biblioteca-pulsar
```

As três consultas devem retornar vazias. Uma nova subida com `docker compose up -d` cria um acervo vazio.

## 10. Referências

- Apache Pulsar 4.0.6. [Código da versão](https://github.com/apache/pulsar/tree/v4.0.6), [standalone em Docker](https://pulsar.apache.org/docs/4.0.x/getting-started-docker/) e [conceitos de mensageria](https://pulsar.apache.org/docs/4.0.x/concepts-messaging/).
- Apache Pulsar. [API WebSocket](https://pulsar.apache.org/docs/4.0.x/client-libraries-websocket/) e [implementação do consumidor na versão 4.0.6](https://github.com/apache/pulsar/blob/v4.0.6/pulsar-websocket/src/main/java/org/apache/pulsar/websocket/ConsumerHandler.java).
- Node.js 22.14.0. [API WebSocket](https://nodejs.org/download/release/v22.14.0/docs/api/globals.html#class-websocket).

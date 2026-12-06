# Descoberta de serviços com Consul · Qual sala está disponível?

## 1. Visão geral

Imagine dois painéis da faculdade que oferecem o mesmo serviço. Se um deles parar, como um cliente novo encontra o outro sem editar uma lista de IPs? Vamos registrar duas instâncias com o nome **painel**, consultar esse nome por DNS e acompanhar uma falha pela API e pelo DNS, com apoio do navegador. A resposta esperada passa de **dois endereços para um** e volta a dois na recuperação.

![O servidor responde ao aluno. Um agente verifica as salas A e B por HTTP e informa a saúde ao servidor.](imagens/arquitetura.png)

O agente testa cada página. O servidor mantém o catálogo e responde às consultas. O cliente escolhe um endereço e se conecta diretamente ao serviço. Uma conexão aberta pode cair mesmo que a próxima consulta já indique uma instância saudável. O health check periódico introduz um atraso de detecção. Este laboratório demonstra descoberta, sem garantia de prazo de tempo real.

Um balanceador como HAProxy também pode verificar saúde e encaminhar as próprias requisições. DNS estático basta para um serviço de endereço estável quando a aplicação já trata indisponibilidade. Consul faz sentido quando os clientes precisam descobrir quais instâncias podem atender agora. Temos apenas um servidor do catálogo, por simplicidade. A redundância demonstrada é a dos painéis.

## 2. Conceitos mínimos

| Termo | Onde aparece na prática |
|---|---|
| Serviço | Nome lógico compartilhado pelas duas salas, `painel`. |
| Instância | Uma cópia executável do serviço, com seu próprio IP e ID. |
| Catálogo | Registro dos serviços, seus endereços e nós. |
| Agente cliente | Processo Consul que registra as salas e executa seus testes HTTP. |
| Servidor Consul | Nó responsável pelo catálogo e que aqui também responde DNS. |
| Health check | Requisição periódica à página. Falhas tornam a instância crítica. |
| Registro A | Resposta DNS com um endereço IPv4. Uma consulta pode devolver vários. |

## 3. Pré-requisitos

Fedora 44 Workstation (ambiente testado), Bash, Python 3, curl, Docker Engine com plugin Compose v2 ou posterior, `dig` (pacote `bind-utils`), navegador e acesso à internet para baixar as imagens uma vez. Versões fixas: Consul **1.21.5** e BusyBox **1.37.0**. Reserve inicialmente **1 GiB de RAM e 1 GiB de disco livres** para o laboratório, além do sistema e do Docker. Essa é uma margem de planejamento. Depois de subir, veja o consumo real com `docker stats --no-stream $(docker compose ps -q)` e o tamanho das imagens com `docker compose images`.

| Função | Host → contêiner | Acesso |
|---|---|---|
| Interface web e API | 18500 → 8500/TCP | Somente 127.0.0.1 |
| DNS | 18600 → 8600/UDP e TCP | Somente 127.0.0.1 |
| HTTP das salas | sem publicação → 8080/TCP | Rede do laboratório |
| Comunicação Consul | sem publicação → 8300/TCP, 8301/TCP e UDP, 8302/TCP e UDP | RPC, gossip LAN e gossip WAN do servidor |

A rede dedicada usa `172.29.74.0/24`. A turma participa pelo teclado do apresentador. No macOS ou Windows, use Docker Desktop em modo de contêineres Linux. Para os comandos de terminal, use Bash com dig (por exemplo, WSL com integração Docker e pacote dnsutils no Ubuntu). Confira:

```bash
docker version
docker compose version
dig -v
```

Espere as seções Client e Server, a versão do Compose e a versão do DiG. Se faltar Docker, siga a instalação oficial para Fedora na seção 10 e inicie o serviço com `sudo systemctl enable --now docker`. Para instalar dig no Fedora, use `sudo dnf install bind-utils curl python3`.

## 4. Instalação

Abra o terminal na pasta que contém este README e o arquivo Compose. Todos os comandos do tutorial partem daqui.

```bash
docker compose config -q
docker compose up -d
docker compose ps
docker compose exec servidor consul members
```

A validação retorna sem texto. A subida cria quatro contêineres e a rede do projeto. Aguarde alguns segundos até que apareçam **servidor / server / alive** e **agente / client / alive** em `consul members`. Os outros dois contêineres executam as páginas HTTP. Estar com o contêiner em execução é apenas a primeira verificação.

## 5. Configuração

O Compose publica as portas no loopback e mantém os dados dos dois nós em volumes nomeados. O agente usa `-retry-join=servidor` para localizar o servidor mesmo quando eles iniciam em ordens diferentes. O sufixo `:ro,Z` do diretório de configuração o monta para leitura com rótulo SELinux privado para o agente no Fedora.

Os arquivos `config/sala-a.hcl` e `config/sala-b.hcl` registram as instâncias. Compare os campos:

| Campo | Sala A | Sala B | Por que importa |
|---|---|---|---|
| name | painel | painel | Agrupa as respostas sob o mesmo nome. |
| id | sala-a | sala-b | Permite acompanhar a falha individualmente. |
| address | 172.29.74.11 | 172.29.74.12 | IP que o cliente recebe. |
| port | 8080 | 8080 | Porta HTTP dentro da rede. |
| check.http | http://172.29.74.11:8080/ | http://172.29.74.12:8080/ | O agente tenta abrir cada página a cada 2 s, com timeout de 1 s. |

Para alterar uma porta publicada, copie `.env.example` para `.env`, edite o número e rode `docker compose up -d`. Substitua a porta correspondente nos comandos manuais. Para mudar o intervalo dos testes, edite `interval` nos dois arquivos e rode `docker compose restart agente`. Confira os registros com:

```bash
docker compose exec servidor consul catalog services
```

Espere encontrar `consul` e `painel`. No navegador, abra **http://127.0.0.1:18500**, clique em **Services → painel** e verifique os dois IDs.

![Interface do Consul com sala A e sala B saudáveis.](imagens/01-servicos-saudaveis.png)

*Figura 2 — Estado inicial observado no Fedora em 05/12/2026.*

## 6. Demonstração

Siga [o roteiro cronometrado](roteiro-demo.md) de 3 + 7 + 5 minutos. Comece pedindo a um colega que execute:

```bash
dig @127.0.0.1 -p 18600 painel.service.consul. A +short | sort
```

A saída tem duas linhas, `172.29.74.11` e `172.29.74.12`. O ponto final consulta o nome completo. O comando sort apenas estabiliza a ordem de exibição. Para associar um endereço a uma sala, faça uma requisição HTTP de dentro da rede do laboratório:

```bash
docker compose exec sala-b wget -qO- http://172.29.74.11:8080/
```

O cliente executado na sala B lê **Sala A** na página servida pela outra instância.

## 7. Verificação e teste de falhas

```bash
docker compose stop sala-a
dig @127.0.0.1 -p 18600 painel.service.consul. A +short | sort
docker compose exec sala-b wget -qO- http://172.29.74.12:8080/
```

Repita a consulta por alguns segundos até restar só **.12**. O HTTP devolve **Sala B**. A instância A continua cadastrada, com verificação crítica na API. A interface pode exibir um estado divergente (veja a seção 8). O catálogo lembra o registro cadastrado, mas a resposta DNS filtra a instância crítica. Confirme os estados diretamente pela API (porta padrão):

```bash
curl -fsS http://127.0.0.1:18500/v1/health/checks/painel | python3 -c 'import json,sys; [print(c["ServiceID"], ":", c["Status"]) for c in json.load(sys.stdin)]'
```

Saída observada: `sala-a : critical` e `sala-b : passing`.

![Terminal com sala A parada, estado crítico na API e apenas o IP da sala B no DNS.](imagens/02-servico-indisponivel.png)

*Figura 3 — Falha simulada e disponibilidade da sala B.*

Recupere:

```bash
docker compose start sala-a
dig @127.0.0.1 -p 18600 painel.service.consul. A +short | sort
```

Repita até **.11** e **.12** voltarem. Execute novamente a consulta à API: ambas devem estar `passing`.

![Terminal com as duas salas em execução, passing na API e dois IPs no DNS.](imagens/03-servicos-recuperados.png)

*Figura 4 — Recuperação confirmada. A ordem dos IPs pode variar.*

 Para repetir o ciclo inteiro e conferir automaticamente as três respostas DNS e o HTTP, rode `bash verificar.sh`. O encerramento esperado é **Teste concluído: 2 → 1 → 2 endereços.**

## 8. Problemas comuns

| Sintoma | Diagnóstico e correção |
|---|---|
| Erro real durante a elaboração: `'service' expected a map or struct, got "slice"` | O primeiro arquivo HCL repetia o bloco singular service. A versão entregue usa um arquivo por instância, lidos pelo agente no mesmo diretório. |
| O terminal informa falta de permissão no socket do Docker | Teste `sudo docker info`. Se funcionar, use sudo nos comandos Docker ou configure o acesso conforme a documentação oficial. Para o verificador, use `sudo bash verificar.sh`. |
| A página abre, mas o DNS ainda não retornou os dois IPs | Confira `docker compose exec servidor consul members` e `docker compose logs --tail=30 agente`. Aguarde a eleição inicial e o primeiro teste HTTP bem-sucedido. |
| Porta ocupada ao subir | Ajuste PORTA_UI ou PORTA_DNS em .env conforme a seção 5. Confira a publicação com `docker compose port servidor 8500`. |
| Docker relata sobreposição de redes | Escolha uma sub-rede privada livre, ajuste subnet, os dois IPs no Compose, nos HCL, nos comandos e no verificador. Recrie a rede com down e up -d. |
| A consulta retorna os dois endereços logo após parar A | O agente ainda precisa observar a falha. Repita a consulta diretamente ao Consul e confira o estado pela API. |
| Erro observado: `no configuration file provided: not found` | O terminal estava fora da pasta do tutorial. Entre na pasta que contém docker-compose.yml e verificar.sh e repita. |
| Interface mostra as duas instâncias verdes mesmo com A parada | No ensaio, a lista geral indicou falha, mas a tela de instâncias mostrou ambas saudáveis. A API confirmou A critical e B passing, e o DNS retornou apenas .12. Use API e DNS para validar; a causa visual não foi determinada. |

### Validação prática em 05/12/2026

| Ambiente | Valor observado |
|---|---|
| Sistema | Fedora 44 Workstation |
| Docker Engine | 29.8.1 |
| Docker Compose | v5.6.1 |
| Consul | 1.21.5 |
| BusyBox | 1.37.0 |
| Limite de memória exibido pelo Docker | 15,33 GiB |

O script `bash verificar.sh` terminou com **Teste concluído: 2 → 1 → 2 endereços.** A sala B respondeu HTTP durante a falha. O teste manual confirmou A `critical` (timeout HTTP), B `passing` (HTTP 200) e, após a recuperação, ambas `passing`.

| Contêiner | RAM | CPU |
|---|---:|---:|
| agente | 30,79 MiB | 0,33% |
| servidor | 41,93 MiB | 0,43% |
| sala-a | 472 KiB | 0,00% |
| sala-b | 492 KiB | 0,00% |
| Total aproximado | 73,66 MiB | 0,76% |

Medição pontual com os quatro contêineres ativos, sem carga adicional, usando `docker stats --no-stream $(docker compose ps -q)`. A soma não inclui o daemon Docker nem o sistema operacional e não representa um requisito mínimo garantido.

![Versões e consumo dos quatro contêineres no Fedora.](imagens/04-consumo-recursos.png)

*Figura 5 — Medição real dos recursos.*

A revisão independente em máquina limpa, a gravação do ensaio e a conferência da limpeza ainda precisam ser realizadas.

## 9. Limpeza

```bash
docker compose down -v --remove-orphans
docker compose ps -a
docker volume ls --filter name=sdtr-consul_
```

Os dois últimos comandos devem exibir apenas os cabeçalhos. A limpeza apaga os dados deste laboratório. As imagens baixadas continuam disponíveis para a aula. Para reiniciar do zero, execute `docker compose up -d` novamente.

## 10. Referências

- [Distribuição oficial do Consul 1.21.5](https://releases.hashicorp.com/consul/1.21.5/) e [imagem oficial HashiCorp](https://hub.docker.com/r/hashicorp/consul).
- [Consul · Consultas DNS estáticas de serviços](https://developer.hashicorp.com/consul/docs/discover/service/static). Documentação contínua aplicada à versão 1.21.5.
- [Consul · Definição de serviços](https://developer.hashicorp.com/consul/docs/reference/service) e [verificações de saúde](https://developer.hashicorp.com/consul/docs/reference/service/health-check).
- [Docker Engine no Fedora](https://docs.docker.com/engine/install/fedora/) e [referência de Compose](https://docs.docker.com/reference/compose-file/). Modelo validado com Compose v2.39.4.
- [BusyBox · imagem e versões](https://hub.docker.com/_/busybox). Imagem usada: 1.37.0.

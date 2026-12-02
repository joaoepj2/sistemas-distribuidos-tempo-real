# Tutorial: RabbitMQ com Python e Docker Compose

**Tema:** mensageria e comunicação assíncrona em sistemas distribuídos  
**Software:** RabbitMQ 4.1.2  
**Data:** 02/12/2026

> Este laboratório usa um broker RabbitMQ e dois processos clientes (produtor e consumidor) na mesma máquina. Não é um cluster de brokers e não demonstra replicação entre nós.

## 1. Visão geral

Em sistemas distribuídos, serviços precisam trocar informações sem necessariamente estarem ativos ao mesmo tempo. O RabbitMQ atua como broker: recebe mensagens dos produtores, armazena-as em filas e as entrega aos consumidores.

**Quando usar:** integração assíncrona entre serviços, processamento em segundo plano e distribuição de tarefas.  
**Quando não usar:** comunicação simples que exige resposta síncrona imediata ou quando a operação de um broker não se justifica.  
**Alternativas:** Apache Kafka, NATS e ActiveMQ Artemis.

### Arquitetura

```text
+-------------+       AMQP       +-------------------+
| produtor.py | ---------------> | RabbitMQ / fila   |
+-------------+                  +---------+---------+
                                           |
                                           v
                                  +-------------------+
                                  | consumidor.py     |
                                  +-------------------+
```

## 2. Conceitos mínimos

- **Broker:** intermediário que recebe e encaminha mensagens.
- **Produtor:** aplicação que publica mensagens.
- **Consumidor:** aplicação que recebe e processa mensagens.
- **Fila:** estrutura que armazena mensagens.
- **Exchange:** componente que encaminha mensagens para filas.
- **Routing key:** chave usada no roteamento.
- **ACK:** confirmação de processamento pelo consumidor.
- **AMQP:** protocolo de mensageria utilizado pelo RabbitMQ.

## 3. Pré-requisitos

- Windows 10/11, Linux ou macOS.
- Docker Desktop com Docker Compose.
- Python 3.10 ou superior e PyCharm/VS Code.
- Portas locais 5672 (AMQP) e 15672 (painel).
- Internet na primeira execução para baixar a imagem.

As portas estão vinculadas a `127.0.0.1`, limitando o acesso à própria máquina.

## 4. Instalação

1. Copie `.env.example` para `.env`.
2. Abra o terminal na pasta do tutorial.
3. Instale as dependências: `pip install -r requirements.txt`.
4. Inicie o broker: `docker compose up -d`.
5. Confira: `docker compose ps`.
6. Acesse `http://localhost:15672` e entre com as credenciais do `.env` (padrão: `labuser` / `labpassword`).

## 5. Configuração

O Compose usa a imagem fixa `rabbitmq:4.1.2-management`, publica as portas AMQP e de gerenciamento, cria volume nomeado e rede Docker própria. O arquivo `.env.example` documenta as variáveis. O `.env` real fica fora do Git por estar no `.gitignore`.

A fila `mensagens` é durável. O produtor publica no exchange padrão (`exchange=""`) usando o nome da fila como routing key. `delivery_mode=2` solicita persistência da mensagem.

## 6. Demonstração

1. Inicie o consumidor em um terminal: `python consumidor.py`.
2. Em outro terminal, execute `python produtor.py`.
3. Digite uma mensagem.
4. Observe a mensagem aparecer no terminal do consumidor.
5. No painel, abra **Queues and Streams** e selecione `mensagens`.

Para testar mais de um consumidor, abra outro terminal e execute `python consumidor.py` novamente. Os processos competem pelas mensagens da mesma fila.

## 7. Verificação e teste de falha

Com o consumidor parado, envie mensagens pelo produtor. No painel, o contador **Ready** da fila deve aumentar. Inicie novamente o consumidor e observe as mensagens serem entregues e o contador diminuir.

Isso demonstra a indisponibilidade temporária do consumidor e o desacoplamento temporal. **Limitação:** não testa queda de broker nem replicação entre brokers; isso exigiria cluster com múltiplos nós e filas replicadas.

## 8. Problemas comuns

| Sintoma | Causa provável | Solução |
|---|---|---|
| `Connection refused` na 5672 | Broker parado ou iniciando | `docker compose ps`; aguarde a inicialização |
| Falha de autenticação | Credenciais divergentes | Confira `.env`; se já existe volume, recrie o ambiente se necessário |
| `No module named pika` | Dependência ausente | `pip install -r requirements.txt` |
| Porta em uso | Outro serviço ocupa 5672/15672 | Encerre o conflito ou altere a porta à esquerda no Compose |
| Mensagem não chega | Consumidor parado ou fila diferente | Confira consumidor e nome `mensagens` |

## 9. Limpeza

Parar contêineres preservando dados: `docker compose down`.

Apagar também o volume e reiniciar do zero: `docker compose down -v`. Este comando apaga os dados do laboratório.

## 10. Referências

- RabbitMQ: https://www.rabbitmq.com/docs
- Tutoriais RabbitMQ: https://www.rabbitmq.com/tutorials
- Cliente Pika: https://pika.readthedocs.io/
- Docker Compose: https://docs.docker.com/compose/

**Reprodutibilidade:** imagem fixada em `rabbitmq:4.1.2-management` e Pika em `1.3.2`. Valide novamente em outra máquina antes de afirmar que houve teste em máquina limpa.
## Evidências de execução

### Consumidor Direct
![Consumidor Direct](imagens/consumidor-direct.png)

### Consumidor Direct - segunda execução
![Consumidor Direct 1](imagens/consumidor-direct1.png)

### Fila com mensagens pendentes
![Fila com mensagens pendentes](imagens/fila-mensagens-pendentes.png)

### Produtor Topic
![Produtor Topic](imagens/produtor-topic.png)

### Produtor Topic - segunda execução
![Produtor Topic 1](imagens/produtor-topic1.png)

### Resultado da análise 1
![Resultado da análise 1](imagens/resultado-analise-1.png)

### Resultado da análise 2
![Resultado da análise 2](imagens/resultado-analise-2.png)

### Resultado da análise 3
![Resultado da análise 3](imagens/resultado-analise-3.png)

### Resultado da análise 4
![Resultado da análise 4](imagens/resultado-analise-4.png)

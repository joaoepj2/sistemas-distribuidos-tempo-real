# Tutorial: Replicação e Tolerância a Falhas com Redis

## 1. Visão geral
O Redis é um armazenamento de estrutura de dados em memória, amplamente utilizado como cache distribuído e banco de dados chave-valor. Em sistemas distribuídos, ele resolve problemas de latência de acesso a dados e gargalos de leitura através de replicação assíncrona. Alternativas incluem Memcached e Valkey. Não deve ser usado como banco de dados principal para dados relacionais complexos que exigem transações ACID estritas em disco.

```text
[Cliente Escrita] ---> (redis-primario :16379)
                              |
                              | Replicação Assíncrona
                              v
[Cliente Leitura] ---> (redis-replica  :16380)
```

## 2. Conceitos mínimos
* **Chave-Valor:** Modelo de dados onde cada registro é identificado por uma chave única associada a um valor.
* **Nó Primário (Master):** Instância que aceita operações de escrita e leitura, propagando alterações para as réplicas.
* **Réplica (Slave/Replica):** Instância somente leitura que mantém uma cópia sincronizada do nó primário.
* **Replicação Assíncrona:** O primário confirma a escrita ao cliente antes de garantir que a réplica recebeu o dado, priorizando baixa latência.
* **AOF (Append-Only File):** Mecanismo de persistência que registra cada operação de escrita em log para recuperação após reinicialização.

## 3. Pré-requisitos
* **Sistema Operacional:** Linux (testado em Ubuntu 22.04; em Windows/macOS usar Docker Desktop).
* **Software:** Docker Engine 24+ e Docker Compose v2+.
* **Portas:** `16379` (Nó Primário) e `16380` (Nó Réplica).
* **Hardware:** ~50 MB de memória RAM livre e ~100 MB de espaço em disco.
* **Data de teste:** 02/12/2026.

## 4. Instalação
Copie o arquivo de variáveis de ambiente e suba os contêineres em segundo plano:

```bash
cp .env.example .env
docker compose up -d
```

## 5. Configuração
Toda a configuração é injetada via parâmetros no `docker-compose.yml` para manter o ambiente enxuto:
* `--appendonly yes`: Garante que os dados não sejam perdidos se o contêiner reiniciar.
* `--requirepass`: Exige senha para qualquer cliente que tente ler ou escrever.
* `--masterauth`: Fornece a senha do nó primário para que a réplica consiga se autenticar e baixar os dados.
* `--replicaof redis-primario 6379`: Define que este nó é uma cópia subordinada ao contêiner `redis-primario`.

## 6. Demonstração
**1. Escrever um dado no nó primário:**
```bash
docker exec -it redis-primario redis-cli -a senha_lab_sdtr_2026 SET curso "Sistemas Distribuidos"
```
*Saída esperada:* `OK`

**2. Ler o dado replicado no nó secundário:**
```bash
docker exec -it redis-replica redis-cli -a senha_lab_sdtr_2026 GET curso
```
*Saída esperada:* `"Sistemas Distribuidos"`

**3. Testar bloqueio de escrita na réplica (garantia de consistência):**
```bash
docker exec -it redis-replica redis-cli -a senha_lab_sdtr_2026 SET teste "falha"
```
*Saída esperada:* `(error) READONLY You can't write against a read only replica.`

## 7. Verificação e teste de falhas
**1. Verificar status da replicação no primário:**
```bash
docker exec -it redis-primario redis-cli -a senha_lab_sdtr_2026 INFO replication
```
*Saída esperada:* Deve exibir `role:master` e `connected_slaves:1`.

**2. Provocar falha derrubando o nó primário:**
```bash
docker stop redis-primario
```

**3. Validar disponibilidade de leitura na réplica durante a queda:**
```bash
docker exec -it redis-replica redis-cli -a senha_lab_sdtr_2026 GET curso
```
*Saída esperada:* `"Sistemas Distribuidos"` (o sistema continua servindo leituras mesmo com o primário fora do ar, embora novas escritas fiquem indisponíveis até a promoção da réplica).

## 8. Problemas comuns
* **Erro `Bind for 0.0.0.0:16379 failed: port is already allocated`:** Outra aplicação está usando a porta. Altere o mapeamento no `docker-compose.yml` (ex: `"26379:6379"`).
* **Erro `NOAUTH Authentication required`:** O comando `redis-cli` foi executado sem a flag `-a senha_lab_sdtr_2026` ou o arquivo `.env` não foi criado antes do `up`.

## 9. Limpeza
Para derrubar os contêineres, remover a rede criada e apagar os volumes de dados:

```bash
docker compose down -v
```

## 10. Referências
* Documentação Oficial do Redis (Versão 7.2 - Replicação): https://redis.io

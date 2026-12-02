# Roteiro de Demonstração em Sala (15 minutos)

## Ato 1: Subir o ambiente (3 minutos)
1. **Ação:** Executar `cp .env.example .env && docker compose up -d` e `docker ps`.
   * **Saída esperada:** Dois contêineres ativos (`redis-primario` e `redis-replica`).
2. **Ação:** Verificar conexão entre nós:
   `docker exec -it redis-primario redis-cli -a senha_lab_sdtr_2026 INFO replication`
   * **Saída esperada:** `connected_slaves:1`.

## Ato 2: Funcionar e participação da turma (7 minutos)
1. **Ação:** Inserir dado no primário:
   `docker exec -it redis-primario redis-cli -a senha_lab_sdtr_2026 SET turma "2026"`
   * **Saída esperada:** `OK`.
2. **Participação:** Pedir para um colega na rede local consultar a réplica pelo IP da máquina na porta `16380` (ou rodar localmente):
   `docker exec -it redis-replica redis-cli -a senha_lab_sdtr_2026 GET turma`
   * **Saída esperada:** `"2026"`.
3. **Ação:** Tentar escrever na réplica:
   `docker exec -it redis-replica redis-cli -a senha_lab_sdtr_2026 SET turma "hack"`
   * **Saída esperada:** Erro `READONLY`.

## Ato 3: Provocar falha e fechamento (5 minutos)
1. **Ação:** Derrubar o nó primário: `docker stop redis-primario`.
2. **Ação:** Consultar a réplica novamente:
   `docker exec -it redis-replica redis-cli -a senha_lab_sdtr_2026 GET turma`
   * **Saída esperada:** `"2026"` (prova de disponibilidade para leitura).
3. **Ação:** Religar o primário (`docker start redis-primario`) e mostrar que a réplica reconecta automaticamente.
4. **Frase de fechamento:** *"Esta demonstração ilustra como a **replicação assíncrona** aumenta a **disponibilidade** de leitura e tolerância a falhas de um nó, ao custo de **consistência eventual** e indisponibilidade temporária de escrita caso o nó primário caia sem um mecanismo de eleição automático como o Redis Sentinel."*

## Plano B
* As imagens `redis:7.2.4-alpine` já foram baixadas previamente (`docker compose pull`) para não depender da internet da sala.
* Caso o terminal falhe, há uma gravação de execução completa salva localmente para exibição.

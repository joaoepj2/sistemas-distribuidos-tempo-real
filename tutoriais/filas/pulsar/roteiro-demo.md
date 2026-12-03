# Demonstração em sala · 15 minutos + 5 de perguntas

**Antes da aula.** Rode `docker compose pull` com internet e `docker compose up -d --pull never` para ensaiar offline. Deixe o ambiente pré-iniciado e uma segunda janela com `docker compose logs -f --tail=8 posto-a posto-b`. Abra previamente a [reprodução da sessão de terminal](imagens/replay.html) no navegador. Se a subida demorar, use o ambiente aquecido. Se o computador falhar, mostre a gravação em outro dispositivo. Todos os comandos partem de `tutoriais/filas/pulsar`.

| Minutos | O que fazer | O que mostrar |
| --- | --- | --- |
| 0–3 · Subir | `docker compose up -d`, `docker compose ps`, `docker compose exec balcao node lab.mjs estado`. | Quatro serviços. Espere dois postos e zero pendências. Explique que os dois usam a assinatura triagem. |
| 3–7 · Funcionar | Peça a um colega que abra o formulário pelo IPv4 do notebook na porta 18080 e registre um livro. Alternativa: `docker compose exec balcao node lab.mjs enviar "Geografia do Brasil"`. | O colega lê o ID do recibo. A turma procura o mesmo ID nos logs de um posto. |
| 7–10 · Conferir | Consulte `docker compose logs --tail=12 posto-a posto-b` e `docker compose exec balcao node lab.mjs estado`. | Relacione ACK e pendências. Peça que a turma preveja o que acontecerá se um posto ler e cair antes do ACK. |
| 10–12 · Interromper | Execute o bloco A abaixo, aguardando a indicação do posto A. | O Atlas foi entregue, mas segue sem ACK. Ainda é possível publicar outro livro. |
| 12–14 · Recuperar | Execute o bloco B abaixo. | B recebe o Atlas com o mesmo ID. Após as confirmações o backlog volta a zero. |
| 14–15 · Fechar | `docker compose start posto-a` e confira `estado`. | “O balcão continuou recebendo livros enquanto a triagem estava parada. A assinatura durável e o ACK permitiram retomar o trabalho.” |

**Bloco A.** Pare B, espere apenas um posto em `estado` e envie o Atlas. Só execute o comando de interrupção depois de ver `AGUARDANDO_ACK`.

```sh
docker compose stop posto-b
docker compose exec balcao node lab.mjs estado
docker compose exec balcao node lab.mjs enviar "Atlas do campus" --pausar
docker compose logs --tail=8 posto-a
docker compose kill -s SIGKILL posto-a
docker compose exec balcao node lab.mjs enviar "Contos da cidade"
docker compose exec balcao node lab.mjs estado
```

**Bloco B.** Com zero postos e duas pendências, reinicie o broker. Espere `healthy` antes da próxima consulta. Repita a leitura dos logs até enxergar os dois ACKs.

```sh
docker compose restart pulsar
docker compose ps
docker compose exec balcao node lab.mjs estado
docker compose start posto-b
docker compose logs --tail=14 posto-b
docker compose exec balcao node lab.mjs estado
```

**15–20 min · Perguntas.** Por que o Atlas voltou? A recebeu o registro e caiu antes de confirmar. Como provar que é o mesmo? Compare o ID no recibo, em A e em B. Por que o segundo livro sobreviveu ao reinício? O tópico é persistente, a assinatura é durável e o volume foi preservado. E se o broker único parar? Até ele voltar, o balcão perde o acesso ao serviço.

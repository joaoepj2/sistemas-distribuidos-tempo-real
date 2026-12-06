# Roteiro de aula · 15 minutos + 5 de perguntas

**Pergunta inicial:** “Se existem duas cópias do painel e uma cai, como o próximo cliente descobre a que ainda funciona?” Abra o terminal na pasta do tutorial. Os exemplos usam as portas padrão.

| Tempo | Ação e comando a mostrar | O que a turma deve ver |
|---|---|---|
| 0:00–1:00 | Mostre o diagrama do README. Aponte o servidor que responde DNS e o agente que testa as páginas. | Dois componentes Consul, duas instâncias de painel. |
| 1:00–2:00 | Rode `docker compose up -d` e `docker compose ps`. Se já iniciou antes, mostre `docker compose logs --tail=6 servidor`. | Quatro contêineres em execução. |
| 2:00–3:00 | Rode `docker compose exec servidor consul members`. | servidor e agente em estado alive. |
| 3:00–5:00 | Abra http://127.0.0.1:18500 e entre em Services → painel. Mostre os IDs e o caminho HTTP de um check no arquivo HCL. | sala-a e sala-b saudáveis sob o mesmo nome. |
| 5:00–7:00 | Convide um colega ao teclado para executar `dig @127.0.0.1 -p 18600 painel.service.consul. A +short \| sort`. Peça que leia os dois finais de IP. | .11 e .12, uma linha por sala. |
| 7:00–10:00 | O colega faz `docker compose exec sala-b wget -qO- http://172.29.74.11:8080/` e repete trocando .11 por .12. Pergunte qual endereço deve desaparecer se a sala A cair. | “Sala A” na primeira requisição, “Sala B” na segunda. |
| 10:00–12:00 | Rode `docker compose stop sala-a`. Repita a consulta dig da linha anterior de DNS até restar um IP. Mostre a consulta à API abaixo; use o navegador apenas como apoio. | Resta .12 no DNS. A critical, B passing na API. |
| 12:00–13:00 | Rode `docker compose exec sala-b wget -qO- http://172.29.74.12:8080/`. | Sala B responde enquanto A está parada. |
| 13:00–14:30 | Rode `docker compose start sala-a` e repita a consulta dig até aparecerem dois IPs. | A volta ao conjunto descoberto após passar no check. |
| 14:30–15:00 | Feche em uma frase: “A descoberta de serviços usa verificações de saúde para que o cliente encontre uma instância disponível mesmo depois que a outra falha.” | Relacione o resultado à disponibilidade. |
| 15:00–20:00 | Perguntas da turma. | Por que houve atraso? O agente verifica a cada 2 s. E se o único servidor cair? Perdemos o ponto de consulta deste laboratório. |

### Consulta de saúde para usar durante a falha e a recuperação

```bash
curl -fsS http://127.0.0.1:18500/v1/health/checks/painel | python3 -c 'import json,sys; [print(c["ServiceID"], ":", c["Status"]) for c in json.load(sys.stdin)]'
```

No ensaio real, a interface de instâncias exibiu estado divergente; priorize a API e o DNS. Após recuperar A, repita a consulta e mostre ambos passing.

### Plano B para deixar pronto no Fedora

1. Com internet, rode `docker compose pull`, `docker compose up -d` e `bash verificar.sh`. Espere a confirmação 2 → 1 → 2.
2. Antes da aula, mantenha o ambiente iniciado. Na segunda janela deixe aberta a página do Consul ou um terminal com `docker compose logs -f agente`. A turma pode operar no seu próprio teclado, inclusive offline.
3. Grave o ensaio real **antes da aula**. O utilitário script grava a saída e o tempo. No terminal da pasta do tutorial, rode:

   ```bash
   script -q -e -T demo.tempo -c 'bash verificar.sh' demo.terminal
   scriptreplay -d 2 -t demo.tempo demo.terminal
   ```

   Use a gravação somente depois de verificar que o teste terminou com sucesso e que a reprodução mostra os dois IPs, a falha e a recuperação. Se usa sudo para Docker, faça antes `sudo -v` e, no primeiro comando, troque `bash verificar.sh` por `sudo bash verificar.sh`. Guarde os dois arquivos juntos.
4. Se a subida travar na aula, passe à janela já preparada. Se o laboratório estiver indisponível, reproduza o ensaio e peça à turma que preveja o resultado antes da falha.

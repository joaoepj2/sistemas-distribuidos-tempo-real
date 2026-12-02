# Roteiro de validação prática (15 minutos)

Mantido como documentação de reprodução e teste; não depende de apresentação oral.

| Tempo | Ação | Resultado esperado |
|---|---|---|
| 0–3 min | `docker compose up -d` e `docker compose ps` | Cinco serviços em execução. |
| 3–10 min | Executar as consultas A, CNAME, SRV, externa e TTL da seção 6 do README | Respostas corretas e cache observável. |
| 10–15 min | Executar a falha e recuperação descritas na seção 7 | dns2 atende após dns1 parar, inclusive com cache limpo. |

Teste complementar: mudança do registro e do serial, verificação antes/depois do TTL.

Plano B: baixar as imagens com antecedência, guardar logs e capturas reais, usar as consultas internas caso a Internet esteja indisponível. Se o teste falhar, registrar o problema e corrigir; não apresentar a saída esperada como evidência real.

## Validação realizada

Em 02/12/2026, foram executados os testes de inicialização, consultas A nos dois servidores e no resolvedor, cache compartilhado, falha do DNS 1 e recuperação. As capturas e valores observados estão na seção 7 do README. Também foram validados os registros CNAME e SRV, a resolução externa, a alteração de registro e a expiração do TTL. O consumo de memória foi registrado. A revisão cruzada e a reprodução independente em outra máquina ainda não foram comprovadas.

## Evidência complementar - Teste de limpeza

Teste realizado em 02/12/2026.

- Cinco contêineres removidos com sucesso.
- Rede coredns_dns-lab removida.
- Nenhum contêiner do laboratório restante.
- Arquivos de configuração preservados.

**Resultado: aprovado.**

![Teste de limpeza](imagens/13-teste-limpeza.png)

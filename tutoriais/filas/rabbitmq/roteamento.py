import os
import sys
import pika

MODO = sys.argv[1] if len(sys.argv) > 1 else ""
if MODO not in ("direct", "topic"):
    print("Uso: python roteamento.py direct|topic")
    sys.exit(1)

credenciais = pika.PlainCredentials(
    os.environ["RABBITMQ_USER"],
    os.environ["RABBITMQ_PASS"]
)
conexao = pika.BlockingConnection(
    pika.ConnectionParameters(host="rabbitmq", credentials=credenciais)
)
canal = conexao.channel()
canal.confirm_delivery()

if MODO == "direct":
    exchange = "lab.direct"
    tipo = "direct"
    filas = {"lab.direct.erros": "erro", "lab.direct.informacoes": "info"}
    mensagens = [
        ("erro", "Falha ao conectar ao banco"),
        ("info", "Sistema iniciado corretamente"),
        ("erro", "Tempo limite excedido"),
    ]
else:
    exchange = "lab.topic"
    tipo = "topic"
    filas = {"lab.topic.pedidos": "pedido.*", "lab.topic.pagamentos": "pagamento.#"}
    mensagens = [
        ("pedido.criado", "Novo pedido recebido"),
        ("pedido.cancelado", "Pedido cancelado"),
        ("pagamento.pix.aprovado", "PIX aprovado"),
        ("pagamento.cartao.negado", "Cartao recusado"),
    ]

canal.exchange_declare(exchange=exchange, exchange_type=tipo, durable=True)
print(f"\n[CONFIGURACAO] Exchange: {exchange}")
print(f"[CONFIGURACAO] Tipo: {tipo}")
for fila, chave in filas.items():
    canal.queue_declare(queue=fila, durable=True)
    canal.queue_bind(exchange=exchange, queue=fila, routing_key=chave)
    # Reinicia apenas as filas deste experimento para tornar os totais repetiveis.
    canal.queue_purge(queue=fila)
    print(f"[BINDING] {fila} recebe {chave}")
print("\n[PUBLICACAO]")
for chave, mensagem in mensagens:
    canal.basic_publish(
        exchange=exchange,
        routing_key=chave,
        body=mensagem.encode("utf-8"),
        properties=pika.BasicProperties(delivery_mode=pika.DeliveryMode.Persistent),
        mandatory=True
    )
    print(f"[ENVIADA] {chave}: {mensagem}")
print("\n[VERIFICACAO]")
for fila in filas:
    resultado = canal.queue_declare(queue=fila, passive=True)
    print(f"[FILA] {fila}: {resultado.method.message_count} mensagens")
conexao.close()
print("\n[OK] Teste de roteamento concluido.")

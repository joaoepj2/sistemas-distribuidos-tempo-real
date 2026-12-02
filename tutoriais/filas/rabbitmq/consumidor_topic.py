import os
import pika
from dotenv import load_dotenv

load_dotenv()

usuario = os.getenv("RABBITMQ_USER", "labuser")
senha = os.getenv("RABBITMQ_PASSWORD", "labpassword")

credenciais = pika.PlainCredentials(usuario, senha)

conexao = pika.BlockingConnection(
    pika.ConnectionParameters(
        host="localhost",
        port=5672,
        credentials=credenciais
    )
)

canal = conexao.channel()

canal.exchange_declare(
    exchange="eventos_topic",
    exchange_type="topic",
    durable=True
)

canal.queue_declare(queue="fila_pedidos_topic", durable=True)

canal.queue_bind(
    exchange="eventos_topic",
    queue="fila_pedidos_topic",
    routing_key="pedido.*"
)

def receber_mensagem(ch, method, properties, body):
    mensagem = body.decode("utf-8")
    print(f"Mensagem recebida: {mensagem}")
    print(f"Chave de roteamento: {method.routing_key}")
    ch.basic_ack(delivery_tag=method.delivery_tag)

canal.basic_qos(prefetch_count=1)

canal.basic_consume(
    queue="fila_pedidos_topic",
    on_message_callback=receber_mensagem
)

print("Consumidor Topic aguardando mensagens...")

try:
    canal.start_consuming()
except KeyboardInterrupt:
    print("\nConsumidor encerrado.")
finally:
    conexao.close()
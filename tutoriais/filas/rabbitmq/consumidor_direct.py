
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
    exchange="exchange_direct",
    exchange_type="direct",
    durable=True
)

canal.queue_declare(
    queue="fila_direct",
    durable=True
)

canal.queue_bind(
    exchange="exchange_direct",
    queue="fila_direct",
    routing_key="pedido"
)

def receber_mensagem(ch, method, properties, body):
    mensagem = body.decode("utf-8")
    print(f"Mensagem recebida: {mensagem}")
    ch.basic_ack(delivery_tag=method.delivery_tag)

canal.basic_qos(prefetch_count=1)

canal.basic_consume(
    queue="fila_direct",
    on_message_callback=receber_mensagem
)

print("Aguardando mensagens Direct... CTRL+C para encerrar.")

try:
    canal.start_consuming()
except KeyboardInterrupt:
    print("\nConsumidor encerrado.")
finally:
    if conexao.is_open:
        conexao.close()

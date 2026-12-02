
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

# Cria um exchange do tipo direct
canal.exchange_declare(
    exchange="exchange_direct",
    exchange_type="direct",
    durable=True
)

# Cria uma fila durável
canal.queue_declare(
    queue="fila_direct",
    durable=True
)

# Liga a fila ao exchange usando uma routing key
canal.queue_bind(
    exchange="exchange_direct",
    queue="fila_direct",
    routing_key="pedido"
)

mensagem = input("Digite a mensagem: ")

canal.basic_publish(
    exchange="exchange_direct",
    routing_key="pedido",
    body=mensagem.encode("utf-8"),
    properties=pika.BasicProperties(delivery_mode=2)
)

print(f"Mensagem enviada: {mensagem}")

conexao.close()

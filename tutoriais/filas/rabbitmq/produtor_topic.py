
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

# Cria um exchange do tipo topic
canal.exchange_declare(
    exchange="exchange_topic",
    exchange_type="topic",
    durable=True
)

mensagem = input("Digite a mensagem: ")

canal.basic_publish(
    exchange="exchange_topic",
    routing_key="pedido.novo",
    body=mensagem.encode("utf-8"),
    properties=pika.BasicProperties(delivery_mode=2)
)

print(f"Mensagem enviada: {mensagem}")
print("Routing key: pedido.novo")

conexao.close()

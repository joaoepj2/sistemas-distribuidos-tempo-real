import os
import pika
from dotenv import load_dotenv

load_dotenv()
usuario = os.getenv("RABBITMQ_USER", "labuser")
senha = os.getenv("RABBITMQ_PASSWORD", "labpassword")
credenciais = pika.PlainCredentials(usuario, senha)
conexao = pika.BlockingConnection(
    pika.ConnectionParameters(host="localhost", port=5672, credentials=credenciais)
)
canal = conexao.channel()
canal.queue_declare(queue="mensagens", durable=True)

mensagem = input("Digite a mensagem que deseja enviar: ").strip()
if not mensagem:
    mensagem = "Mensagem de teste do produtor RabbitMQ"

canal.basic_publish(
    exchange="",
    routing_key="mensagens",
    body=mensagem.encode("utf-8"),
    properties=pika.BasicProperties(delivery_mode=2),
)
print(f"Mensagem enviada: {mensagem}")
conexao.close()

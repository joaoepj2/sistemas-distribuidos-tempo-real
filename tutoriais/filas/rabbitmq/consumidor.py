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

def receber_mensagem(ch, method, properties, body):
    mensagem = body.decode("utf-8")
    print(f"Mensagem recebida: {mensagem}")
    ch.basic_ack(delivery_tag=method.delivery_tag)

canal.basic_qos(prefetch_count=1)
canal.basic_consume(queue="mensagens", on_message_callback=receber_mensagem)
print("Aguardando mensagens. Para encerrar, pressione CTRL+C.")
try:
    canal.start_consuming()
except KeyboardInterrupt:
    print("\\nConsumidor encerrado.")
finally:
    if conexao.is_open:
        conexao.close()

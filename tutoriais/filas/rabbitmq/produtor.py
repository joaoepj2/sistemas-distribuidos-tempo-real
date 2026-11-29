import os
import pika

credenciais = pika.PlainCredentials(
    os.environ["RABBITMQ_USER"],
    os.environ["RABBITMQ_PASS"]
)

conexao = pika.BlockingConnection(
    pika.ConnectionParameters(host="rabbitmq", credentials=credenciais)
)
canal = conexao.channel()
canal.queue_declare(queue="tarefas", durable=True)
canal.confirm_delivery()

for numero in range(1, 6):
    mensagem = f"Tarefa numero {numero}"
    canal.basic_publish(
        exchange="",
        routing_key="tarefas",
        body=mensagem.encode("utf-8"),
        properties=pika.BasicProperties(delivery_mode=pika.DeliveryMode.Persistent),
        mandatory=True
    )
    print(f"[PRODUTOR] Enviada: {mensagem}", flush=True)

conexao.close()
print("[PRODUTOR] Envio concluido.", flush=True)

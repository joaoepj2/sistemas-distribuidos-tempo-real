import os
import time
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
canal.basic_qos(prefetch_count=1)
simular_falha = os.getenv("SIMULAR_FALHA", "0") == "1"

def processar(canal, metodo, propriedades, corpo):
    mensagem = corpo.decode("utf-8")
    print(f"[CONSUMIDOR] Recebida: {mensagem}", flush=True)
    if simular_falha:
        print("[FALHA] Mensagem recebida, mas sem ACK.", flush=True)
        print("[FALHA] Aguardando interrupcao do container...", flush=True)
        time.sleep(120)
    canal.basic_ack(delivery_tag=metodo.delivery_tag)
    print("[CONSUMIDOR] ACK enviado.", flush=True)

canal.basic_consume(queue="tarefas", on_message_callback=processar, auto_ack=False)
print("[CONSUMIDOR] Aguardando mensagens...", flush=True)
try:
    canal.start_consuming()
except KeyboardInterrupt:
    canal.stop_consuming()
finally:
    if conexao.is_open:
        conexao.close()

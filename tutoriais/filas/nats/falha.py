import asyncio
import os
import sys
import nats
from nats.js.api import ConsumerConfig, AckPolicy

STREAM = "LAB_FALHAS"
ASSUNTO = "lab.falhas"
DURAVEL = "recuperador-lab"

async def main():
    modo = sys.argv[1] if len(sys.argv) > 1 else ""
    if modo not in ("publicar", "falhar", "recuperar"):
        print("Uso: python falha.py publicar|falhar|recuperar")
        sys.exit(1)
    nc = await nats.connect(os.getenv("NATS_URL", "nats://nats:4222"))
    js = nc.jetstream()
    await js.add_stream(name=STREAM, subjects=[ASSUNTO])
    if modo == "publicar":
        confirmacao = await js.publish(ASSUNTO, b"Mensagem que precisa ser recuperada")
        print(f"[PUBLICADOR] Mensagem armazenada. Sequencia: {confirmacao.seq}", flush=True)
    else:
        assinatura = await js.pull_subscribe(
            ASSUNTO, durable=DURAVEL, stream=STREAM,
            config=ConsumerConfig(durable_name=DURAVEL, ack_policy=AckPolicy.EXPLICIT, ack_wait=5.0)
        )
        print("[CONSUMIDOR] Buscando mensagem...", flush=True)
        mensagens = await assinatura.fetch(batch=1, timeout=10)
        mensagem = mensagens[0]
        print("[CONSUMIDOR] Recebida: " + mensagem.data.decode("utf-8"), flush=True)
        if modo == "falhar":
            print("[FALHA] Encerrando sem enviar ACK.", flush=True)
            os._exit(1)  # falha proposital para demonstrar reentrega
        await mensagem.ack_sync()
        print("[RECUPERACAO] ACK confirmado pelo servidor.", flush=True)
    await nc.drain()

if __name__ == "__main__":
    asyncio.run(main())

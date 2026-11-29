import asyncio
import os
import sys
import nats

STREAM = "LAB_EVENTOS"
ASSUNTO = "lab.eventos"
CONSUMIDOR = "processador-lab"

async def main():
    modo = sys.argv[1] if len(sys.argv) > 1 else ""
    if modo not in ("publicar", "consumir"):
        print("Uso: python jetstream.py publicar|consumir")
        sys.exit(1)
    nc = await nats.connect(os.getenv("NATS_URL", "nats://nats:4222"))
    js = nc.jetstream()
    await js.add_stream(name=STREAM, subjects=[ASSUNTO])
    if modo == "publicar":
        print("[JETSTREAM] Publicando mensagens...", flush=True)
        for numero in range(1, 6):
            mensagem = f"Evento persistente {numero}"
            confirmacao = await js.publish(ASSUNTO, mensagem.encode("utf-8"))
            print(f"[PUBLICADOR] {mensagem} | Sequencia: {confirmacao.seq}", flush=True)
        print("[JETSTREAM] Publicacao concluida.", flush=True)
    else:
        print("[CONSUMIDOR] Buscando mensagens armazenadas...", flush=True)
        assinatura = await js.pull_subscribe(ASSUNTO, durable=CONSUMIDOR, stream=STREAM)
        mensagens = await assinatura.fetch(batch=5, timeout=10)
        for mensagem in mensagens:
            print("[CONSUMIDOR] Recebida: " + mensagem.data.decode("utf-8"), flush=True)
            await mensagem.ack()
            print("[CONSUMIDOR] ACK enviado.", flush=True)
        print(f"[CONSUMIDOR] Total recebido: {len(mensagens)}", flush=True)
    await nc.drain()

if __name__ == "__main__":
    asyncio.run(main())

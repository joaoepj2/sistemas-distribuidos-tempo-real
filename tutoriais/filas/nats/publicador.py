import asyncio
import os
import nats

async def main():
    nc = await nats.connect(os.getenv("NATS_URL", "nats://nats:4222"))
    assunto = "eventos.notificacoes"
    for numero in range(1, 6):
        mensagem = f"Notificacao numero {numero}"
        await nc.publish(assunto, mensagem.encode("utf-8"))
        await nc.flush()
        print(f"[PUBLICADOR] Enviada: {mensagem}", flush=True)
        await asyncio.sleep(0.4)
    await nc.drain()
    print("[PUBLICADOR] Concluido.", flush=True)

if __name__ == "__main__":
    asyncio.run(main())

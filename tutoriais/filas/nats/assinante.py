import asyncio
import os
import sys
import nats

async def main():
    nome = sys.argv[1] if len(sys.argv) > 1 else "A"
    nc = await nats.connect(os.getenv("NATS_URL", "nats://nats:4222"))
    sub = await nc.subscribe("eventos.notificacoes")
    await nc.flush()  # garante assinatura ativa antes de publicar
    print(f"[ASSINANTE {nome}] Aguardando mensagens...", flush=True)
    recebidas = 0
    async for msg in sub.messages:
        print(f"[ASSINANTE {nome}] Recebida: {msg.data.decode('utf-8')}", flush=True)
        recebidas += 1
        if recebidas == 5:
            break
    await nc.drain()
    print(f"[ASSINANTE {nome}] Concluido.", flush=True)

if __name__ == "__main__":
    asyncio.run(main())

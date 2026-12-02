"""Servidor gRPC do laboratório, escrito em Python.

Implementa o serviço `sdtr.laboratorio.v1.Laboratorio` definido em
proto/laboratorio.proto. Os módulos `laboratorio_pb2` e `laboratorio_pb2_grpc`
não estão no repositório: são gerados a partir do .proto no `docker build`.

Além do serviço em si, o servidor registra dois serviços padrão do gRPC:

* Health checking (grpc.health.v1.Health): o cliente Go o consulta para saber
  se esta réplica pode receber chamadas.
* Reflection: permite que ferramentas como o grpcurl descubram a API sem ter
  o arquivo .proto (usado pelos colegas na demonstração).
"""

import logging
import os
import signal
import socket
import threading
import time
from concurrent import futures

import grpc
from grpc_health.v1 import health, health_pb2, health_pb2_grpc
from grpc_reflection.v1alpha import reflection

import laboratorio_pb2 as pb
import laboratorio_pb2_grpc as pb_grpc

NOME = os.environ.get("NOME_SERVIDOR") or socket.gethostname()
PORTA = int(os.environ.get("PORTA", "50051"))
# Nome completo do serviço, lido do próprio contrato: sdtr.laboratorio.v1.Laboratorio
SERVICO = pb.DESCRIPTOR.services_by_name["Laboratorio"].full_name

log = logging.getLogger(NOME)


class Laboratorio(pb_grpc.LaboratorioServicer):
    """Implementação das duas RPCs do contrato."""

    def __init__(self):
        # O servidor atende várias chamadas ao mesmo tempo (pool de threads),
        # então o contador precisa de trava.
        self._trava = threading.Lock()
        self._atendimentos = 0

    def Saudar(self, request, context):
        if not request.nome.strip():
            # Erros em gRPC são códigos de status padronizados, não exceções
            # da linguagem: o cliente Go recebe INVALID_ARGUMENT.
            context.abort(grpc.StatusCode.INVALID_ARGUMENT, "o campo 'nome' é obrigatório")

        with self._trava:
            self._atendimentos += 1
            numero = self._atendimentos

        if request.atraso_ms > 0:
            time.sleep(request.atraso_ms / 1000)
            # O deadline viaja com a chamada. Se o cliente já desistiu, não
            # adianta responder: o trabalho foi desperdiçado.
            if not context.is_active():
                log.warning("pedido #%d de %s: o cliente desistiu (deadline) antes da resposta",
                            numero, request.nome)
                return pb.SaudacaoReply()

        log.info("pedido #%d: %s (cliente em %s)", numero, request.nome,
                 request.linguagem_cliente or "?")
        return pb.SaudacaoReply(
            mensagem=f"Olá, {request.nome}! Quem responde é {NOME}.",
            servidor=NOME,
            linguagem_servidor="python",
            atendimentos=numero,
        )

    def ContagemRegressiva(self, request, context):
        if not 1 <= request.inicio <= 100:
            context.abort(grpc.StatusCode.INVALID_ARGUMENT, "'inicio' deve estar entre 1 e 100")
        intervalo = (request.intervalo_ms or 500) / 1000

        log.info("contagem regressiva a partir de %d iniciada", request.inicio)
        for valor in range(request.inicio, -1, -1):
            if not context.is_active():
                log.info("contagem interrompida: o cliente saiu")
                return
            yield pb.ContagemReply(valor=valor, servidor=NOME)
            if valor:
                time.sleep(intervalo)
        log.info("contagem regressiva concluída")


def main():
    logging.basicConfig(level=logging.INFO, datefmt="%H:%M:%S",
                        format="%(asctime)s [%(name)s] %(message)s")

    servidor = grpc.server(futures.ThreadPoolExecutor(max_workers=10))
    pb_grpc.add_LaboratorioServicer_to_server(Laboratorio(), servidor)

    saude = health.HealthServicer()
    health_pb2_grpc.add_HealthServicer_to_server(saude, servidor)

    reflection.enable_server_reflection(
        (SERVICO, health.SERVICE_NAME, reflection.SERVICE_NAME), servidor)

    # Sem TLS: aceitável só em laboratório (ver seção 5 do README).
    servidor.add_insecure_port(f"[::]:{PORTA}")
    servidor.start()

    # "" representa o servidor como um todo; SERVICO, o serviço específico.
    for nome_servico in ("", SERVICO):
        saude.set(nome_servico, health_pb2.HealthCheckResponse.SERVING)
    log.info("servidor gRPC (Python, grpcio %s) ouvindo na porta %d", grpc.__version__, PORTA)

    # Desligamento elegante: `docker compose stop` envia SIGTERM.
    # 1. Avisa pelo health check que esta réplica vai sair (NOT_SERVING);
    #    o cliente para de mandar chamadas novas para cá.
    # 2. Espera as chamadas em andamento terminarem (grace) e fecha.
    # Um `docker compose kill` (SIGKILL) pula tudo isso: é a falha "de verdade".
    encerrar = threading.Event()

    def ao_receber_sinal(sinal, _quadro):
        log.info("sinal %s recebido: marcando NOT_SERVING e encerrando com elegância",
                 signal.Signals(sinal).name)
        saude.enter_graceful_shutdown()
        encerrar.set()

    signal.signal(signal.SIGTERM, ao_receber_sinal)
    signal.signal(signal.SIGINT, ao_receber_sinal)

    while not encerrar.wait(1):
        pass

    time.sleep(1)  # dá tempo de os clientes receberem o NOT_SERVING
    servidor.stop(grace=5).wait()
    log.info("servidor encerrado")


if __name__ == "__main__":
    main()

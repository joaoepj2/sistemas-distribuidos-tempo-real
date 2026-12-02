"""Health check usado pelo Docker (healthcheck do docker-compose.yml).

Faz uma chamada gRPC de verdade ao serviço padrão de saúde do próprio
servidor: sai com 0 se a resposta for SERVING e com 1 em qualquer outro caso.
"""

import sys

import grpc
from grpc_health.v1 import health_pb2, health_pb2_grpc

try:
    with grpc.insecure_channel("localhost:50051") as canal:
        resposta = health_pb2_grpc.HealthStub(canal).Check(
            health_pb2.HealthCheckRequest(service=""), timeout=2)
    sys.exit(0 if resposta.status == health_pb2.HealthCheckResponse.SERVING else 1)
except grpc.RpcError as erro:
    print(f"health check falhou: {erro.code().name}", file=sys.stderr)
    sys.exit(1)

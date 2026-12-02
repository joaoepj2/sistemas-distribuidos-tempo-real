# Servidor gRPC em Python.
# Contexto de build: a pasta do tutorial (tutoriais/rpc/grpc), para enxergar proto/.
FROM python:3.12.10-slim-bookworm

ENV PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

COPY servidor/requirements.txt .
RUN pip install -r requirements.txt

# Gera laboratorio_pb2.py (mensagens) e laboratorio_pb2_grpc.py (stub e servicer)
# a partir do contrato. É o mesmo .proto que o cliente Go usa.
COPY proto/ proto/
RUN python -m grpc_tools.protoc -I proto \
      --python_out=. --grpc_python_out=. \
      proto/laboratorio.proto

COPY servidor/servidor.py servidor/saude.py ./

USER nobody
EXPOSE 50051
CMD ["python", "servidor.py"]

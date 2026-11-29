FROM python:3.12.16-slim
WORKDIR /app
RUN pip install --no-cache-dir nats-py==2.11.0
COPY publicador.py assinante.py jetstream.py falha.py ./

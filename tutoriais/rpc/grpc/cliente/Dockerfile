# Cliente gRPC em Go (build em dois estágios).
# Contexto de build: a pasta do tutorial (tutoriais/rpc/grpc), para enxergar proto/.

# ---- estágio 1: gera o código a partir do .proto e compila
FROM golang:1.24.2-alpine3.21 AS build

# protoc (compilador do Protocol Buffers) + os dois plugins de Go, versões fixas
RUN apk add --no-cache protoc protobuf-dev \
 && go install google.golang.org/protobuf/cmd/protoc-gen-go@v1.36.6 \
 && go install google.golang.org/grpc/cmd/protoc-gen-go-grpc@v1.5.1

WORKDIR /src
COPY cliente/go.mod cliente/go.sum ./
RUN go mod download

# Gera laboratorio.pb.go (mensagens) e laboratorio_grpc.pb.go (stub do cliente)
COPY proto/ /proto/
RUN mkdir -p laboratoriopb \
 && protoc -I /proto \
      --go_out=laboratoriopb --go_opt=paths=source_relative \
      --go-grpc_out=laboratoriopb --go-grpc_opt=paths=source_relative \
      /proto/laboratorio.proto

COPY cliente/main.go ./
RUN CGO_ENABLED=0 go build -trimpath -o /out/cliente .

# ---- estágio 2: imagem final pequena, só com o binário
FROM alpine:3.21.3
COPY --from=build /out/cliente /usr/local/bin/cliente
USER nobody
ENTRYPOINT ["cliente"]
CMD ["saudar"]

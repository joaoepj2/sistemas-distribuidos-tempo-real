// Cliente gRPC do laboratório, escrito em Go.
//
// Usa o MESMO contrato (proto/laboratorio.proto) que o servidor em Python. O
// pacote laboratoriopb não está no repositório: é gerado no `docker build`.
//
// Subcomandos:
//
//	cliente saudar   [-vezes N] [-intervalo 1s] [-prazo 2s] [-atraso 0s] [-nome X]
//	cliente contagem [-inicio 10] [-intervalo 500ms]
//
// O alvo padrão é lista:///servidor-1:50051,servidor-2:50051: as duas réplicas,
// pelo resolvedor "lista" definido neste arquivo. O cliente abre uma conexão
// com cada uma e distribui as chamadas entre elas. Para comparar com a
// descoberta por DNS, use -alvo dns:///servidores:50051.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"sort"
	"strings"
	"syscall"
	"time"
	_ "time/tzdata" // fuso horário embutido (a imagem final não tem tzdata)

	"google.golang.org/grpc"
	"google.golang.org/grpc/backoff"
	"google.golang.org/grpc/credentials/insecure"
	_ "google.golang.org/grpc/health" // habilita o health check feito pelo cliente
	"google.golang.org/grpc/resolver"
	"google.golang.org/grpc/status"

	pb "sdtr/grpc/cliente/laboratoriopb"
)

// Configuração de serviço do gRPC:
//   - round_robin: distribui as chamadas entre todas as réplicas conectadas
//     (o padrão, pick_first, mandaria tudo para a primeira).
//   - healthCheckConfig: o cliente acompanha o serviço de saúde de cada réplica
//     e deixa de usar a que responder NOT_SERVING, antes mesmo de ela cair.
// Alvo padrão: as duas réplicas, pelo resolvedor "lista" definido abaixo.
const alvoPadrao = "lista:///servidor-1:50051,servidor-2:50051"

const configServico = `{
  "loadBalancingConfig": [{"round_robin": {}}],
  "healthCheckConfig": {"serviceName": "sdtr.laboratorio.v1.Laboratorio"}
}`

func main() {
	if len(os.Args) < 2 {
		uso()
	}
	switch os.Args[1] {
	case "saudar":
		saudar(os.Args[2:])
	case "contagem":
		contagem(os.Args[2:])
	default:
		uso()
	}
}

func uso() {
	fmt.Fprintln(os.Stderr, "uso: cliente saudar|contagem [opções]   (use -h para ver as opções)")
	os.Exit(2)
}

// Resolvedor de nomes "lista": lista:///servidor-1:50051,servidor-2:50051
//
// No gRPC, descobrir QUAIS servidores existem é trabalho de um resolvedor
// plugável (DNS, Consul, etcd, Kubernetes...). Este é o mais simples possível:
// uma lista fixa de réplicas. O gRPC abre uma conexão com cada uma e, se uma
// cair, fica tentando reconectar sozinho (com backoff) até ela voltar.
//
// Por que não o DNS (dns:///servidores:50051)? Quando uma réplica cai, o DNS
// do Docker para de devolver o IP dela; o gRPC re-resolve o nome e a tira da
// lista. Quando ela volta, nada força uma nova resolução (o resolvedor DNS do
// gRPC não consulta periodicamente) e ela fica sem receber chamadas. Ver a
// seção 8 do README.
type construtorLista struct{}

func (construtorLista) Scheme() string { return "lista" }

func (construtorLista) Build(alvo resolver.Target, cc resolver.ClientConn, _ resolver.BuildOptions) (resolver.Resolver, error) {
	var enderecos []resolver.Address
	var endpoints []resolver.Endpoint
	for _, a := range strings.Split(alvo.Endpoint(), ",") {
		if a = strings.TrimSpace(a); a != "" {
			enderecos = append(enderecos, resolver.Address{Addr: a})
			endpoints = append(endpoints, resolver.Endpoint{Addresses: []resolver.Address{{Addr: a}}})
		}
	}
	if len(enderecos) == 0 {
		return nil, fmt.Errorf("lista de servidores vazia em %q", alvo.URL.String())
	}
	cc.UpdateState(resolver.State{Addresses: enderecos, Endpoints: endpoints})
	return resolvedorLista{}, nil
}

type resolvedorLista struct{}

func (resolvedorLista) ResolveNow(resolver.ResolveNowOptions) {} // a lista não muda
func (resolvedorLista) Close()                                {}

func init() { resolver.Register(construtorLista{}) }

func conectar(alvo string) *grpc.ClientConn {
	conn, err := grpc.NewClient(alvo,
		// Sem TLS: aceitável só em laboratório (ver seção 5 do README).
		grpc.WithTransportCredentials(insecure.NewCredentials()),
		grpc.WithDefaultServiceConfig(configServico),
		// Reconexão rápida para a demonstração: o padrão chega a 120 s entre
		// tentativas, e a réplica que volta demoraria a ser usada.
		grpc.WithConnectParams(grpc.ConnectParams{
			Backoff: backoff.Config{
				BaseDelay:  500 * time.Millisecond,
				Multiplier: 1.5,
				Jitter:     0.2,
				MaxDelay:   3 * time.Second,
			},
			MinConnectTimeout: 2 * time.Second,
		}),
	)
	if err != nil {
		fmt.Fprintln(os.Stderr, "alvo inválido:", err)
		os.Exit(1)
	}
	return conn
}

// saudar faz chamadas unárias em sequência e mostra qual réplica atendeu cada uma.
func saudar(args []string) {
	fs := flag.NewFlagSet("saudar", flag.ExitOnError)
	alvo := fs.String("alvo", variavel("ALVO", alvoPadrao), "endereço do serviço")
	nome := fs.String("nome", variavel("NOME_CLIENTE", "cliente-go"), "nome enviado ao servidor")
	vezes := fs.Int("vezes", 0, "quantidade de chamadas (0 = até Ctrl+C)")
	intervalo := fs.Duration("intervalo", time.Second, "pausa entre chamadas")
	prazo := fs.Duration("prazo", 2*time.Second, "deadline de cada chamada")
	atraso := fs.Duration("atraso", 0, "pede ao servidor para demorar (teste de deadline)")
	fs.Parse(args)

	conn := conectar(*alvo)
	defer conn.Close()
	cliente := pb.NewLaboratorioClient(conn)

	ctx, parar := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer parar()

	fmt.Printf("cliente Go -> %s | round_robin | deadline %v por chamada\n", *alvo, *prazo)

	porServidor := map[string]int{}
	erros := 0
laco:
	for i := 1; *vezes == 0 || i <= *vezes; i++ {
		// O deadline viaja junto com a chamada até o servidor.
		ctxChamada, cancelar := context.WithTimeout(ctx, *prazo)
		inicio := time.Now()
		resp, err := cliente.Saudar(ctxChamada, &pb.SaudacaoRequest{
			Nome:             *nome,
			LinguagemCliente: "go",
			AtrasoMs:         int32(atraso.Milliseconds()),
		})
		cancelar()
		duracao := time.Since(inicio).Round(time.Millisecond)
		hora := time.Now().Format("15:04:05")

		if err != nil {
			if ctx.Err() != nil {
				break // Ctrl+C durante a chamada
			}
			erros++
			st := status.Convert(err)
			fmt.Printf("%s #%03d ERRO %-17s %6v  %s\n", hora, i, st.Code(), duracao, st.Message())
		} else {
			porServidor[resp.Servidor]++
			fmt.Printf("%s #%03d OK   %-17s %6v  atendimento nº %d (%s)\n",
				hora, i, resp.Servidor, duracao, resp.Atendimentos, resp.LinguagemServidor)
		}

		if *vezes != 0 && i == *vezes {
			break
		}
		select {
		case <-ctx.Done():
			break laco
		case <-time.After(*intervalo):
		}
	}
	resumo(porServidor, erros)
}

func resumo(porServidor map[string]int, erros int) {
	nomes := make([]string, 0, len(porServidor))
	for n := range porServidor {
		nomes = append(nomes, n)
	}
	sort.Strings(nomes)
	fmt.Println("--- resumo")
	for _, n := range nomes {
		fmt.Printf("%-12s %d chamadas\n", n, porServidor[n])
	}
	fmt.Printf("%-12s %d chamadas\n", "erros", erros)
}

// contagem abre um stream: várias respostas chegam pela mesma chamada.
func contagem(args []string) {
	fs := flag.NewFlagSet("contagem", flag.ExitOnError)
	alvo := fs.String("alvo", variavel("ALVO", alvoPadrao), "endereço do serviço")
	inicio := fs.Int("inicio", 10, "valor inicial (1 a 100)")
	intervalo := fs.Duration("intervalo", 500*time.Millisecond, "pausa entre mensagens")
	fs.Parse(args)

	conn := conectar(*alvo)
	defer conn.Close()
	cliente := pb.NewLaboratorioClient(conn)

	ctx, parar := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer parar()

	stream, err := cliente.ContagemRegressiva(ctx, &pb.ContagemRequest{
		Inicio:      int32(*inicio),
		IntervaloMs: int32(intervalo.Milliseconds()),
	})
	if err != nil {
		falhar(err)
	}
	for {
		msg, err := stream.Recv()
		if errors.Is(err, io.EOF) {
			fmt.Println("stream encerrado normalmente pelo servidor")
			return
		}
		if err != nil {
			falhar(err)
		}
		fmt.Printf("%s  %3d  (de %s)\n", time.Now().Format("15:04:05"), msg.Valor, msg.Servidor)
	}
}

func falhar(err error) {
	st := status.Convert(err)
	fmt.Printf("ERRO %s: %s\n", st.Code(), st.Message())
	os.Exit(1)
}

func variavel(nome, padrao string) string {
	if v := os.Getenv(nome); v != "" {
		return v
	}
	return padrao
}

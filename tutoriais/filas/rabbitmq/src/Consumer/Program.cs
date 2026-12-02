// CONSUMIDOR: lê de uma fila, "processa" e confirma (ACK) ou rejeita (NACK).
//
// Uso:  dotnet run -c Release -- <nome-do-consumidor> <fila>
//   ex.: dotnet run -c Release -- A tarefas
//        dotnet run -c Release -- C q.pagamentos.aprovados
//
// WORK_MS (padrao 3000) = tempo de "processamento" de cada mensagem.
//
// Comportamentos especiais, decididos pelo TEXTO da mensagem (para demonstrar as falhas):
//   [FALHA] 1a entrega -> NACK com requeue=true  (volta para a fila)
//           2a entrega -> NACK com requeue=false (vai para a DLQ "tarefas.dlq")
//   [CRASH] 1a entrega -> o processo MORRE antes do ACK (simula queda); o broker reentrega a outro consumidor
//   demais  -> ACK

using System.Runtime.InteropServices;
using System.Text;
using RabbitMQ.Client;
using RabbitMQ.Client.Events;
using Sdtr;

if (args.Length < 2)
{
    Console.WriteLine("Uso: <nome> <fila>");
    return 1;
}

string nome = args[0];
string fila = args[1];
int trabalhoMs = int.Parse(Environment.GetEnvironmentVariable("WORK_MS") ?? "3000");

static void Log(string msg) => Console.WriteLine($"{DateTime.Now:HH:mm:ss.fff} {msg}");

await using var connection = await Conn.Factory().CreateConnectionAsync($"sdtr-consumer-{nome}");
await using var channel = await connection.CreateChannelAsync();
await Topology.DeclareAsync(channel);   // garante que a fila existe (idempotente)

// prefetch=1: no máximo 1 mensagem "em mãos" (sem ACK) por consumidor. Sem isso o broker despeja
// várias mensagens no primeiro consumidor e a divisão do trabalho fica injusta.
await channel.BasicQosAsync(prefetchSize: 0, prefetchCount: 1, global: false);

var consumer = new AsyncEventingBasicConsumer(channel);
consumer.ReceivedAsync += async (_, ea) =>
{
    string corpo = Encoding.UTF8.GetString(ea.Body.ToArray());
    bool reentrega = ea.Redelivered;
    Log($"[{nome}] RECEBEU fila={fila} chave={ea.RoutingKey} msg='{corpo}' reentrega={reentrega}");

    if (corpo.Contains("[CRASH]") && !reentrega)
    {
        Log($"[{nome}] SIMULANDO QUEDA: o processo termina SEM enviar ACK");
        Environment.Exit(137);
    }

    await Task.Delay(trabalhoMs);   // trabalho simulado

    if (corpo.Contains("[FALHA]"))
    {
        bool reenfileirar = !reentrega;
        Log($"[{nome}] NACK (requeue={reenfileirar.ToString().ToLower()}) msg='{corpo}'");
        await channel.BasicNackAsync(ea.DeliveryTag, multiple: false, requeue: reenfileirar);
        return;
    }

    await channel.BasicAckAsync(ea.DeliveryTag, multiple: false);
    Log($"[{nome}] ACK msg='{corpo}'");
};

// autoAck:false -> confirmação MANUAL. É o que dá a garantia "pelo menos uma vez".
await channel.BasicConsumeAsync(fila, autoAck: false, consumer);
Log($"[{nome}] PRONTO ouvindo a fila '{fila}' (Ctrl+C encerra)");

// Espera sinal de encerramento (Ctrl+C ou SIGTERM) e fecha conexão de forma limpa.
using var cts = new CancellationTokenSource();
Console.CancelKeyPress += (_, e) => { e.Cancel = true; cts.Cancel(); };
using var sigterm = PosixSignalRegistration.Create(PosixSignal.SIGTERM, ctx => { ctx.Cancel = true; cts.Cancel(); });
try { await Task.Delay(Timeout.Infinite, cts.Token); } catch (OperationCanceledException) { }

Log($"[{nome}] ENCERRANDO");
return 0;

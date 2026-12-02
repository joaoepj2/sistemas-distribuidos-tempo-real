// PRODUTOR: declara a topologia e publica mensagens persistentes, com confirmação do broker.
//
// Uso:
//   dotnet run -c Release -- setup                       cria exchanges, filas e bindings
//   dotnet run -c Release -- fila   "mensagem"           fila de trabalho "tarefas" (exchange padrão)
//   dotnet run -c Release -- direct <chave> "mensagem"   exchange direct  (chaves: aprovado, recusado)
//   dotnet run -c Release -- topic  <chave> "mensagem"   exchange topic   (ex.: pedidos.novo.sp)
//
// Variável QTD=N publica N mensagens (sufixo " #i"). Marcadores especiais lidos pelo consumidor:
//   [FALHA]  -> o consumidor dá NACK (reenfileira 1x, depois descarta para a DLQ)
//   [CRASH]  -> o consumidor "morre" no meio do processamento, antes do ACK

using System.Text;
using RabbitMQ.Client;
using RabbitMQ.Client.Exceptions;
using Sdtr;

if (args.Length < 1) return Uso();

string modo = args[0];
await using var connection = await Conn.Factory().CreateConnectionAsync("sdtr-producer");

// Publisher confirms: BasicPublishAsync só termina quando o broker CONFIRMA que recebeu (e gravou, se persistente).
await using var channel = await connection.CreateChannelAsync(new CreateChannelOptions(
    publisherConfirmationsEnabled: true, publisherConfirmationTrackingEnabled: true));

// Mensagem "mandatory" que o broker não consegue rotear volta pelo evento BasicReturn (em vez de sumir calada).
int naoRoteaveis = 0;
channel.BasicReturnAsync += (_, ea) =>
{
    naoRoteaveis++;
    Console.WriteLine($"NAO ROTEAVEL: exchange={ea.Exchange} chave='{ea.RoutingKey}' motivo={ea.ReplyText}");
    return Task.CompletedTask;
};

await Topology.DeclareAsync(channel);

if (modo == "setup")
{
    Console.WriteLine("Topologia criada: exchanges, filas duraveis e bindings.");
    return 0;
}

string exchange, chave, texto;
switch (modo)
{
    case "fila" when args.Length >= 2:
        exchange = ""; chave = Topology.QTarefas; texto = string.Join(' ', args.Skip(1));
        break;
    case "direct" when args.Length >= 3:
        exchange = Topology.ExDirect; chave = args[1]; texto = string.Join(' ', args.Skip(2));
        break;
    case "topic" when args.Length >= 3:
        exchange = Topology.ExTopic; chave = args[1]; texto = string.Join(' ', args.Skip(2));
        break;
    default:
        return Uso();
}

// Persistent = grava em disco. Só sobrevive a reinício do broker se a FILA também for durável.
var props = new BasicProperties { Persistent = true, ContentType = "text/plain" };
int qtd = int.Parse(Environment.GetEnvironmentVariable("QTD") ?? "1");

for (int i = 1; i <= qtd; i++)
{
    string corpo = qtd > 1 ? $"{texto} #{i}" : texto;
    try
    {
        await channel.BasicPublishAsync(exchange, chave, mandatory: true, basicProperties: props,
            body: Encoding.UTF8.GetBytes(corpo));
        Console.WriteLine($"ENVIADO exchange='{(exchange == "" ? "(padrao)" : exchange)}' chave='{chave}' msg='{corpo}' (confirmado pelo broker)");
    }
    catch (PublishReturnException)
    {
        // mandatory=true + nenhuma fila ligada a essa chave: o broker devolve a mensagem (aviso já impresso acima).
        naoRoteaveis++;
    }
}

return naoRoteaveis > 0 ? 3 : 0;   // 3 = alguma mensagem não tinha para onde ir

static int Uso()
{
    Console.WriteLine("Uso: setup | fila \"msg\" | direct <chave> \"msg\" | topic <chave> \"msg\"");
    return 1;
}

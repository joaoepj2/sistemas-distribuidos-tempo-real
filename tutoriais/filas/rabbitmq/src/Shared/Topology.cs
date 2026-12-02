// Código compartilhado por Producer e Consumer (incluído nos dois .csproj via <Compile Include>).
//
// Aqui fica a TOPOLOGIA do broker: exchanges, filas, bindings. Declarar é idempotente:
// se o objeto já existe com os MESMOS parâmetros nada acontece; se existir com parâmetros
// diferentes o broker recusa (PRECONDITION_FAILED). Por isso a topologia fica em um único lugar.

using RabbitMQ.Client;

namespace Sdtr;

public static class Conn
{
    private static string Env(string nome, string padrao) =>
        Environment.GetEnvironmentVariable(nome) ?? padrao;

    // Valores padrão = .env.example (laboratório). Sobrescreva com RABBIT_HOST, RABBIT_USER, RABBIT_PASS.
    public static ConnectionFactory Factory() => new()
    {
        HostName = Env("RABBIT_HOST", "127.0.0.1"),
        Port = int.Parse(Env("RABBIT_PORT", "5672")),
        UserName = Env("RABBIT_USER", "sdtr"),
        Password = Env("RABBIT_PASS", "sdtr_lab_123"),
        // Reconexão automática: se o broker reiniciar, o cliente volta sozinho.
        AutomaticRecoveryEnabled = true,
        NetworkRecoveryInterval = TimeSpan.FromSeconds(2),
    };
}

public static class Topology
{
    // Exchanges
    public const string ExDirect = "sdtr.direct";   // roteia por chave EXATA
    public const string ExTopic = "sdtr.topic";     // roteia por padrão (* e #)
    public const string ExDlx = "sdtr.dlx";         // dead-letter exchange: recebe o que foi rejeitado

    // Filas
    public const string QTarefas = "tarefas";                  // fila de trabalho (vários consumidores)
    public const string QTarefasDlq = "tarefas.dlq";           // mensagens rejeitadas sem reenfileirar
    public const string QPagAprovados = "q.pagamentos.aprovados";
    public const string QPagRecusados = "q.pagamentos.recusados";
    public const string QAuditoria = "q.auditoria";            // pedidos.#
    public const string QPedidosSp = "q.pedidos.sp";           // pedidos.*.sp
    public const string QEstoque = "q.estoque";                // estoque.*

    public static async Task DeclareAsync(IChannel ch)
    {
        // --- Dead-letter: tudo que for rejeitado (nack/reject com requeue=false) de "tarefas" cai aqui.
        await ch.ExchangeDeclareAsync(ExDlx, ExchangeType.Fanout, durable: true);
        await ch.QueueDeclareAsync(QTarefasDlq, durable: true, exclusive: false, autoDelete: false);
        await ch.QueueBindAsync(QTarefasDlq, ExDlx, routingKey: "");

        // --- Fila de trabalho. Exchange padrão ("") roteia pelo NOME da fila.
        //     durable: sobrevive a reinício do broker. x-dead-letter-exchange: destino das rejeitadas.
        await ch.QueueDeclareAsync(QTarefas, durable: true, exclusive: false, autoDelete: false,
            arguments: new Dictionary<string, object?> { ["x-dead-letter-exchange"] = ExDlx });

        // --- DIRECT: a chave da mensagem precisa ser IGUAL à chave do binding.
        await ch.ExchangeDeclareAsync(ExDirect, ExchangeType.Direct, durable: true);
        await ch.QueueDeclareAsync(QPagAprovados, durable: true, exclusive: false, autoDelete: false);
        await ch.QueueDeclareAsync(QPagRecusados, durable: true, exclusive: false, autoDelete: false);
        await ch.QueueBindAsync(QPagAprovados, ExDirect, routingKey: "aprovado");
        await ch.QueueBindAsync(QPagRecusados, ExDirect, routingKey: "recusado");

        // --- TOPIC: chave com palavras separadas por ponto; "*" = exatamente 1 palavra, "#" = 0 ou mais.
        await ch.ExchangeDeclareAsync(ExTopic, ExchangeType.Topic, durable: true);
        await ch.QueueDeclareAsync(QAuditoria, durable: true, exclusive: false, autoDelete: false);
        await ch.QueueDeclareAsync(QPedidosSp, durable: true, exclusive: false, autoDelete: false);
        await ch.QueueDeclareAsync(QEstoque, durable: true, exclusive: false, autoDelete: false);
        await ch.QueueBindAsync(QAuditoria, ExTopic, routingKey: "pedidos.#");
        await ch.QueueBindAsync(QPedidosSp, ExTopic, routingKey: "pedidos.*.sp");
        await ch.QueueBindAsync(QEstoque, ExTopic, routingKey: "estoque.*");
    }
}

import http from 'node:http';
import { once } from 'node:events';

const base = process.env.PULSAR_HTTP || 'http://pulsar:8080';
const destino = 'persistent/public/default/devolucoes';
const assinatura = 'triagem';
function socket(tipo, sufixo = '') {
  return new WebSocket(base.replace(/^http/, 'ws') + '/ws/v2/' + tipo + '/' + destino + sufixo);
}
async function publicar(titulo, pausa) {
  if (!titulo?.trim() || titulo.length > 100 || /[\r\n]/.test(titulo)) throw Error('Use um título de 1 a 100 caracteres em uma linha.');
  const ws = socket('producer');
  const signal = AbortSignal.timeout(20000);
  try {
    await once(ws, 'open', {signal});
    const resposta = once(ws, 'message', {signal});
    const payload = Buffer.from(JSON.stringify({titulo, pausa})).toString('base64');
    ws.send(JSON.stringify({payload}));
    const [evento] = await resposta;
    const recibo = JSON.parse(evento.data);
    if (recibo.result !== 'ok') throw Error(recibo.errorMsg || 'Publicação recusada');
    return 'PUBLICADO id=' + recibo.messageId + ' livro=' + titulo;
  } finally { ws.close(); }
}
function posto(nome) {
  const ws = socket('consumer', '/' + assinatura + '?subscriptionType=Shared&subscriptionInitialPosition=Earliest&receiverQueueSize=1&consumerName=' + nome);
  ws.onopen = () => console.log('PRONTO posto=' + nome);
  ws.onmessage = ({data}) => {
    const m = JSON.parse(data);
    const livro = JSON.parse(Buffer.from(m.payload, 'base64').toString());
    const linha = 'posto=' + nome + ' id=' + m.messageId + ' livro=' + livro.titulo;
    console.log('RECEBIDO ' + linha);
    // Somente A segura a mensagem marcada. Ao encerrar A, B poderá confirmá-la.
    if (livro.pausa && nome === 'A') { console.log('AGUARDANDO_ACK ' + linha); return; }
    ws.send(JSON.stringify({messageId: m.messageId}));
    console.log('ACK_ENVIADO ' + linha);
  };
  ws.onerror = () => console.error('Conexão indisponível no posto ' + nome);
  ws.onclose = () => setTimeout(() => posto(nome), 1500);
}
async function estado() {
  const r = await fetch(base + '/admin/v2/' + destino + '/stats?getPreciseBacklog=true', {signal: AbortSignal.timeout(10000)});
  if (!r.ok) throw Error('Consulta ao tópico retornou HTTP ' + r.status);
  const sub = (await r.json()).subscriptions[assinatura];
  if (!sub) throw Error('Aguarde PRONTO em um posto para criar a assinatura.');
  console.log('assinatura=' + assinatura + ' postos=' + sub.consumers.length + ' pendentes=' + sub.msgBacklog);
}
const pagina = '<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Biblioteca</title><style>body{max-width:34rem;margin:12vh auto;padding:1rem;font:1.15rem/1.6 system-ui;color:#183e36;background:#f0f5ef}input,button{padding:.6rem;font:inherit;margin:.3rem 0}button{background:#205943;color:white;border:0}</style><h1>Balcão de devoluções</h1><form method="post"><label>Título do livro<br><input name="livro" required maxlength="100"></label><br><button>Registrar devolução</button></form></html>';
function balcao() {
  http.createServer(async (req, res) => {
    if (req.url !== '/') { res.writeHead(404).end(); return; }
    if (req.method === 'GET') { res.writeHead(200, {'Content-Type':'text/html; charset=utf-8'}).end(pagina); return; }
    if (req.method !== 'POST') { res.writeHead(405).end(); return; }
    let body = '';
    try {
      for await (const parte of req) {
        body += parte;
        if (body.length > 2048) { res.writeHead(413).end(); return; }
      }
      const titulo = new URLSearchParams(body).get('livro');
      if (!titulo?.trim() || titulo.length > 100 || /[\r\n]/.test(titulo)) { res.writeHead(400).end('Confira o título.'); return; }
      const recibo = await publicar(titulo, false);
      res.writeHead(200, {'Content-Type':'text/plain; charset=utf-8'}).end(recibo + '\n');
    } catch { res.writeHead(503).end('O broker ainda nao confirmou. Confira os logs.'); }
  }).listen(8088, '0.0.0.0');
}
const [acao, dado, opcao] = process.argv.slice(2);
try {
  if (acao === 'balcao') balcao();
  else if (acao === 'posto' && ['A','B'].includes(dado)) posto(dado);
  else if (acao === 'estado') await estado();
  else if (acao === 'enviar') console.log(await publicar(dado, opcao === '--pausar'));
  else throw Error('Use balcao, posto A|B, estado ou enviar "livro" [--pausar].');
} catch (e) { console.error(e.message); process.exitCode = 1; }

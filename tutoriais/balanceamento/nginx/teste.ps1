# PowerShell 5.1+ | Execute no diretorio do tutorial
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $MyInvocation.MyCommand.Path)
$port = 8087
if (Test-Path '.env') {
    $linha = Get-Content '.env' | Where-Object { $_ -match '^NGINX_PORT=' } | Select-Object -First 1
    if ($linha) { $port = [int]($linha.Split('=')[1].Trim()) }
}
$url = "http://127.0.0.1:$port/"
$dirEvidencias = Join-Path (Get-Location).Path 'evidencias'
New-Item -ItemType Directory -Force -Path $dirEvidencias | Out-Null
$historico = New-Object 'System.Collections.Generic.List[string]'

function Compose([string[]]$argumentos) {
    & docker compose @argumentos
    if ($LASTEXITCODE -ne 0) { throw "Falhou: docker compose $($argumentos -join ' ')" }
}
function Servidor {
    $pagina = (Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 8).Content
    if ($pagina -match 'SERVIDOR_A') { return 'A' }
    if ($pagina -match 'SERVIDOR_B') { return 'B' }
    throw "Conteudo HTTP nao reconhecido: $pagina"
}
function Esperar-Resposta {
    for ($tentativa=1; $tentativa -le 12; $tentativa++) {
        try { return (Servidor) } catch { Start-Sleep -Seconds 1 }
    }
    throw "Nginx nao respondeu corretamente em $url. Consulte: docker compose logs balanceador"
}
try {
    Write-Host '[1/4] Inicializando balanceador e servidores...'
    Compose -argumentos @('up', '-d', '--force-recreate')
    $null = Esperar-Resposta
    $resultados = @()
    for ($i=1; $i -le 12; $i++) {
        $s = Servidor
        $resultados += $s
        $historico.Add("normal $i => $s")
    }
    if (-not (($resultados -contains 'A') -and ($resultados -contains 'B'))) {
        throw "Falha de balanceamento; respostas: $($resultados -join ', ')"
    }
    Write-Host "[OK] Balanceamento demonstrado: $($resultados -join ', ')"

    Write-Host '[2/4] Simulando falha do servidor A...'
    Compose -argumentos @('stop', 'web-a')
    for ($i=1; $i -le 6; $i++) {
        $s = Servidor
        $historico.Add("falha A $i => $s")
        if ($s -ne 'B') { throw "Com A parado, o retorno foi $s (esperado: B)" }
    }
    Write-Host '[OK] Com A parado, 6/6 respostas vieram do B.'

    Write-Host '[3/4] Reiniciando servidor A...'
    Compose -argumentos @('start', 'web-a')
    Start-Sleep -Seconds 7
    $null = Esperar-Resposta
    $resultados = @()
    for ($i=1; $i -le 12; $i++) {
        $s = Servidor
        $resultados += $s
        $historico.Add("recuperacao $i => $s")
    }
    if (-not (($resultados -contains 'A') -and ($resultados -contains 'B'))) {
        throw "O servidor A nao voltou ao balanceamento: $($resultados -join ', ')"
    }
    Write-Host "[OK] Balanceamento restaurado: $($resultados -join ', ')"

    Write-Host '[4/4] Validando a configuracao Nginx...'
    Compose -argumentos @('exec', '-T', 'balanceador', 'nginx', '-t')
    Write-Host '[APROVADO] Balanceamento, falha e recuperacao validados.'
}
finally {
    $historico | Set-Content -Path (Join-Path $dirEvidencias 'resultado-teste.txt') -Encoding UTF8
    & docker compose start web-a | Out-Null
}

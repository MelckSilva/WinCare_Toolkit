# ==========================================================
# WINCARE TOOLKIT - MANUTENCAO PREVENTIVA PARA WINDOWS
# Windows 10 e Windows 11
#
# Execute pelo arquivo Iniciar.bat, na raiz do repositorio.
# Ele solicita permissao de administrador e chama este script.
# ==========================================================

$ErrorActionPreference = "Stop"

# ==========================================================
# CONFIGURACOES GERAIS
# Altere aqui o nome da ferramenta e as pastas usadas.
# ==========================================================

$NOME_APP                 = "WinCare Toolkit"
$VERSAO_APP               = "1.1.0"
$ID_APP                   = "WinCareToolkit"
$PASTA_APP                = Join-Path $env:ProgramData $ID_APP
$PASTA_RELATORIOS         = Join-Path $PASTA_APP "Relatorios"
# Pasta reserva fica em Documentos, NUNCA no TEMP:
# a limpeza de temporarios apagaria relatorios antigos guardados la.
$PASTA_RELATORIOS_RESERVA = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "$ID_APP\Relatorios"

# Limites usados pelas rotinas
$DIAS_LIMPEZA_TEMP        = 7   # arquivos temporarios mais antigos que isso sao removidos
$PERCENTUAL_MINIMO_DISCO  = 15   # alerta quando o espaco livre fica abaixo deste %
$DIAS_EVENTOS             = 2    # periodo consultado no log de eventos
$MAX_EVENTOS              = 15   # quantidade maxima de eventos listados
$DIAS_MANTER_RELATORIOS   = 30   # relatorios e backups mais antigos sao apagados

$avisos = New-Object 'System.Collections.Generic.List[string]'
$relatorio = $null
$pastaRelatorioAtual = $null
$transcript = $false
$usuarioLogadoCache = $null
$usuarioLogadoConsultado = $false

# ==========================================================
# FUNCOES DE MENSAGEM
# ==========================================================

function Info($msg) {
    Write-Host "[INFO] $msg" -ForegroundColor Cyan
}

function OK($msg) {
    Write-Host "[OK] $msg" -ForegroundColor Green
}

function Aviso($msg) {
    $script:avisos.Add([string]$msg)
    Write-Host "[AVISO] $msg" -ForegroundColor Yellow
}

function Titulo($msg) {
    Write-Host ""
    Write-Host "========================================================"
    Write-Host "$msg" -ForegroundColor Cyan
    Write-Host "========================================================"
}

# ==========================================================
# ANIMACAO DE PROGRESSO
# Os quadros sao escritos direto no console ([Console]::Write),
# que NAO entra no relatorio (Start-Transcript). Assim a tela
# fica animada e o .txt continua limpo.
# ==========================================================

function Testar-ConsoleInterativo {
    try {
        return (-not [Console]::IsOutputRedirected) -and ([Console]::WindowWidth -gt 40)
    }
    catch {
        return $false
    }
}

function Limpar-LinhaConsole {
    try {
        $largura = [Console]::WindowWidth - 1
        [Console]::Write("`r" + (' ' * $largura) + "`r")
    }
    catch { }
}

# Barra "vai e volta" enquanto o processo roda, com tempo decorrido.
function Aguardar-ComAnimacao([Diagnostics.Process]$processo, [string]$nome) {

    $animar = Testar-ConsoleInterativo
    $cronometro = [Diagnostics.Stopwatch]::StartNew()

    $larguraBarra = 24
    $tamanhoBloco = 6
    $posicao = 0
    $direcao = 1
    $giro = @('|', '/', '-', '\')
    $quadro = 0

    while (-not $processo.WaitForExit(100)) {

        if (-not $animar) { continue }

        $barra = (' ' * $posicao) + ('=' * $tamanhoBloco) + (' ' * ($larguraBarra - $tamanhoBloco - $posicao))

        $linha = " {0} [{1}] {2}  {3:hh\:mm\:ss}" -f $giro[$quadro % 4], $barra, $nome, $cronometro.Elapsed

        $maximo = [Console]::WindowWidth - 1
        if ($linha.Length -gt $maximo) { $linha = $linha.Substring(0, $maximo) }

        [Console]::ForegroundColor = 'Cyan'
        [Console]::Write("`r" + $linha.PadRight($maximo))
        [Console]::ResetColor()

        $quadro++
        $posicao += $direcao

        if ($posicao -le 0 -or $posicao -ge ($larguraBarra - $tamanhoBloco)) {
            $direcao = -$direcao
        }
    }

    if ($animar) { Limpar-LinhaConsole }

    return $cronometro.Elapsed
}

# Monta a linha de argumentos, com aspas quando ha espacos.
function Formatar-Argumentos([string[]]$argumentos) {

    $partes = foreach ($a in $argumentos) {
        if ($a -match '[\s"]') {
            $a = $a -replace '(\\*)"', '$1$1\"'
            $a = $a -replace '(\\+)$', '$1$1'
            '"' + $a + '"'
        }
        else {
            $a
        }
    }

    return ($partes -join ' ')
}

# Remove do texto as linhas de progresso que o DISM, o SFC e o
# defrag redesenham com retorno de carro (ex.: "[==== 45.2% ====]").
function Limpar-SaidaProgresso([string]$texto) {

    $linhas = foreach ($linha in ($texto -split "`r?`n")) {

        # Linha redesenhada varias vezes: fica so a ultima versao.
        if ($linha.Contains("`r")) {
            $linha = @($linha -split "`r" | Where-Object { $_.Trim() })[-1]
        }

        if ($linha -match '^\s*\[[=\s\d.,%]*\]\s*$') { continue }

        $linha
    }

    # Junta linhas em branco repetidas.
    $saida = New-Object 'System.Collections.Generic.List[string]'
    $anteriorVazia = $true

    foreach ($linha in $linhas) {
        $vazia = -not ([string]$linha).Trim()

        if ($vazia -and $anteriorVazia) { continue }

        $saida.Add([string]$linha)
        $anteriorVazia = $vazia
    }

    return $saida
}

function Executar-Comando($programa, [string[]]$argumentos, [Text.Encoding]$codificacao = $null) {
    Info "Executando $programa $($argumentos -join ' ')"

    try {
        # Alguns programas (ex.: sfc.exe) escrevem em UTF-16. Sem ajustar a
        # codificacao, a saida aparece como "l e t r a s  e s p a c a d a s".
        if (-not $codificacao) {
            $codificacao = [Console]::OutputEncoding
        }

        $info = New-Object Diagnostics.ProcessStartInfo
        $info.FileName = $programa
        $info.Arguments = Formatar-Argumentos $argumentos
        $info.UseShellExecute = $false
        # Compartilha o console atual: assim o programa usa a mesma
        # pagina de codigo (acentos corretos) da versao anterior.
        $info.CreateNoWindow = $false
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $info.StandardOutputEncoding = $codificacao
        $info.StandardErrorEncoding = $codificacao

        $processo = [Diagnostics.Process]::Start($info)

        # Leitura em segundo plano: evita travar quando a saida e grande.
        $leituraSaida = $processo.StandardOutput.ReadToEndAsync()
        $leituraErro = $processo.StandardError.ReadToEndAsync()

        $duracao = Aguardar-ComAnimacao $processo ([IO.Path]::GetFileName($programa))
        $processo.WaitForExit()

        $texto = $leituraSaida.Result + "`n" + $leituraErro.Result

        foreach ($linha in (Limpar-SaidaProgresso $texto)) {
            Write-Host $linha
        }

        $codigo = $processo.ExitCode
        $processo.Dispose()

        if ($codigo -eq 0) {
            OK ("Comando finalizado sem erro ({0:hh\:mm\:ss})." -f $duracao)
            return $true
        }

        Aviso "Comando $programa retornou codigo $codigo"
        return $false
    }
    catch {
        Limpar-LinhaConsole
        Aviso $_.Exception.Message
        return $false
    }
}

# ==========================================================
# REINICIO PENDENTE
# ==========================================================

function Testar-ReinicioPendente {
    return (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending") -or
           (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired")
}

# ==========================================================
# USUARIO LOGADO
# Quando um administrador diferente autoriza a elevacao,
# $env:USERNAME e $env:TEMP passam a ser os DELE, e nao os
# da pessoa que usa o computador. Estas funcoes descobrem
# quem esta logado de verdade.
# ==========================================================

function Obter-UsuarioLogado {

    # As consultas CIM sao lentas: o resultado e guardado na primeira chamada.
    if ($script:usuarioLogadoConsultado) {
        return $script:usuarioLogadoCache
    }

    $script:usuarioLogadoCache = Consultar-UsuarioLogado
    $script:usuarioLogadoConsultado = $true

    return $script:usuarioLogadoCache
}

function Consultar-UsuarioLogado {
    try {
        $nome = (Get-CimInstance Win32_ComputerSystem).UserName

        # Em sessoes remotas (RDP) o campo acima vem vazio.
        # Nesse caso usamos o dono do processo explorer.exe.
        if (-not $nome) {
            $explorer = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" |
                Select-Object -First 1

            if ($explorer) {
                $dono = Invoke-CimMethod -InputObject $explorer -MethodName GetOwner

                if ($dono.User) {
                    $nome = "$($dono.Domain)\$($dono.User)"
                }
            }
        }

        return $nome
    }
    catch {
        return $null
    }
}

function Obter-PastaTempUsuario([string]$conta) {

    if (-not $conta) { return $null }

    try {
        $sid = (New-Object Security.Principal.NTAccount($conta)).Translate(
            [Security.Principal.SecurityIdentifier]
        ).Value

        $perfil = Get-CimInstance Win32_UserProfile -Filter "SID='$sid'"

        if ($perfil -and $perfil.LocalPath) {
            $temp = Join-Path $perfil.LocalPath "AppData\Local\Temp"

            if (Test-Path -LiteralPath $temp) {
                return $temp
            }
        }
    }
    catch { }

    return $null
}

# ==========================================================
# BUSCA SEGURA DE ITENS ANTIGOS
# Percorre pasta por pasta e PULA atalhos de pasta
# (juncoes / symlinks / reparse points). Assim a limpeza
# nunca "sai" da pasta temporaria para outro lugar do disco.
#
# Devolve arquivos e subpastas antigos. A pasta raiz nunca
# e devolvida. Todas as subpastas sao percorridas, mesmo as
# recentes, para achar arquivos antigos dentro delas.
# ==========================================================

function Obter-ItensAntigos([string]$raiz, [datetime]$limite) {

    $pilha = New-Object 'System.Collections.Generic.Stack[string]'
    $pilha.Push($raiz)

    while ($pilha.Count -gt 0) {

        $atual = $pilha.Pop()

        try {
            $itens = @(Get-ChildItem -LiteralPath $atual -Force -ErrorAction Stop)
        }
        catch {
            # Pasta sem permissao de leitura: apenas ignora.
            continue
        }

        foreach ($item in $itens) {

            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                continue
            }

            if ($item.PSIsContainer) {
                $pilha.Push($item.FullName)
            }

            # Exige que a CRIACAO e a ULTIMA ALTERACAO sejam antigas.
            # Instaladores costumam extrair arquivos mantendo a data
            # original (ex.: 2019); olhar so a alteracao apagaria
            # arquivos de uma instalacao em andamento.
            if ($item.LastWriteTime -lt $limite -and $item.CreationTime -lt $limite) {
                $item
            }
        }
    }
}

# ==========================================================
# RELATORIO AUTOMATICO
# ==========================================================

function Executar-Silencioso($programa, [string[]]$argumentos) {
    try {
        $ErrorActionPreference = 'Continue'
        $null = & $programa @argumentos 2>&1
        return ($LASTEXITCODE -eq 0)
    }
    catch {
        return $false
    }
}

function Testar-AtalhoDePasta([string]$caminho) {
    $item = Get-Item -LiteralPath $caminho -Force -ErrorAction Stop
    return [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
}

# Cria a pasta de relatorios em ProgramData com acesso SOMENTE
# para Administradores e SYSTEM. Por padrao, ProgramData deixa
# qualquer usuario ler os arquivos, e os relatorios contem IPs,
# nomes de usuario e eventos. Devolve $false se nao for seguro usar.
function Preparar-PastaProtegida {

    foreach ($caminho in @($PASTA_APP, $PASTA_RELATORIOS)) {

        New-Item -ItemType Directory -Path $caminho -Force -ErrorAction Stop | Out-Null

        # Um usuario comum pode criar a pasta antes como juncao
        # apontando para outro lugar. Nesse caso, nao mexe em nada.
        if (Testar-AtalhoDePasta $caminho) {
            Aviso "$caminho e um atalho de pasta (juncao). Usando a pasta reserva por seguranca."
            return $false
        }

        # Administradores passam a ser donos (sem /T: nao percorre subpastas).
        $dono = Executar-Silencioso "icacls.exe" @($caminho, "/setowner", "*S-1-5-32-544")

        $acl = Executar-Silencioso "icacls.exe" @(
            $caminho,
            "/inheritance:r",
            "/grant:r", "*S-1-5-32-544:(OI)(CI)F",
            "/grant:r", "*S-1-5-18:(OI)(CI)F"
        )

        if (-not ($dono -and $acl)) {
            Aviso "Nao foi possivel restringir as permissoes de $caminho."
        }
    }

    return $true
}

# Apaga relatorios e backups do proprio app mais antigos que o limite.
function Remover-RelatoriosAntigos([string]$pasta) {

    $limite = (Get-Date).AddDays(-$DIAS_MANTER_RELATORIOS)
    $removidos = 0

    $antigos = @(Get-ChildItem -LiteralPath $pasta -File -Force -Filter "$($ID_APP)_*" -ErrorAction SilentlyContinue |
        Where-Object {
            ($_.Extension -eq ".txt" -or $_.Extension -eq ".pow") -and
            $_.LastWriteTime -lt $limite -and
            -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint)
        })

    foreach ($arquivo in $antigos) {
        try {
            Remove-Item -LiteralPath $arquivo.FullName -Force -ErrorAction Stop
            $removidos++
        }
        catch { }
    }

    if ($removidos -gt 0) {
        Info "Relatorios com mais de $DIAS_MANTER_RELATORIOS dias removidos: $removidos"
    }
}

function Iniciar-Relatorio($nome) {

    $script:avisos.Clear()

    $pasta = $PASTA_RELATORIOS
    $pastaOk = $false

    try {
        $pastaOk = Preparar-PastaProtegida
    }
    catch {
        $pastaOk = $false
    }

    if (-not $pastaOk) {
        $pasta = $PASTA_RELATORIOS_RESERVA
        New-Item -ItemType Directory -Path $pasta -Force | Out-Null
    }

    $script:pastaRelatorioAtual = $pasta

    $arquivo = "$($ID_APP)_$($env:COMPUTERNAME)_$(Get-Date -Format 'yyyyMMdd_HHmmss_fff').txt"

    $script:relatorio = Join-Path $pasta $arquivo

    Start-Transcript -Path $script:relatorio -ErrorAction Stop | Out-Null
    $script:transcript = $true

    Titulo "RELATORIO - $nome"

    Info "Ferramenta: $NOME_APP $VERSAO_APP"
    Info "Computador: $env:COMPUTERNAME"
    Info "Data: $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')"
    Info "Executado por: $env:USERDOMAIN\$env:USERNAME"

    $logado = Obter-UsuarioLogado

    if ($logado) {
        Info "Usuario logado: $logado"
    }
    else {
        Info "Usuario logado: nao identificado"
    }

    Info "Relatorio: $script:relatorio"

    Remover-RelatoriosAntigos $pasta
}

function Finalizar-Relatorio {

    Titulo "RESUMO DA MANUTENCAO"

    if ($script:avisos.Count -eq 0) {
        OK "Nenhum alerta registrado."
    }
    else {
        # Write-Host direto: Aviso colocaria esta linha na propria lista.
        Write-Host "[AVISO] Total de alertas: $($script:avisos.Count)" -ForegroundColor Yellow

        foreach ($item in ($script:avisos | Select-Object -Unique)) {
            Write-Host " - $item"
        }
    }

    Info "Nenhuma reinicializacao automatica foi solicitada."
    Info "Relatorio salvo em: $script:relatorio"

    if ($script:transcript) {
        Stop-Transcript | Out-Null
        $script:transcript = $false
    }
}

# ==========================================================
# 1 - INVENTARIO DO COMPUTADOR
# ==========================================================

function Tarefa1 {

    Titulo "[1/11] INVENTARIO DO COMPUTADOR"

    try {
        $so = Get-CimInstance Win32_OperatingSystem
        $pc = Get-CimInstance Win32_ComputerSystem

        Info "Windows: $($so.Caption)"
        Info "Versao: $($so.Version)"
        Info "Fabricante: $($pc.Manufacturer)"
        Info "Modelo: $($pc.Model)"

        $ram = [math]::Round($pc.TotalPhysicalMemory / 1GB, 2)
        $livre = [math]::Round($so.FreePhysicalMemory * 1KB / 1GB, 2)

        Info "RAM instalada: $ram GB"
        Info "RAM livre: $livre GB"

        Info "Ultima inicializacao: $($so.LastBootUpTime)"

        OK "Inventario concluido."
    }
    catch {
        Aviso $_.Exception.Message
    }
}

# ==========================================================
# 2 - ESPACO EM DISCO
# ==========================================================

function Tarefa2 {

    Titulo "[2/11] VERIFICACAO DE DISCO"

    try {
        $discos = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3"

        foreach ($d in $discos) {

            if ($d.Size -le 0) { continue }

            $total = [math]::Round($d.Size / 1GB, 2)
            $livre = [math]::Round($d.FreeSpace / 1GB, 2)
            $percentual = [math]::Round(($d.FreeSpace / $d.Size) * 100, 1)

            Info "Unidade: $($d.DeviceID)"
            Info "Capacidade: $total GB"
            Info "Livre: $livre GB"
            Info "Espaco disponivel: $percentual%"

            if ($percentual -lt $PERCENTUAL_MINIMO_DISCO) {
                Aviso "Pouco espaco em $($d.DeviceID)"
            }
        }

        OK "Analise concluida."
    }
    catch {
        Aviso $_.Exception.Message
    }
}

# ==========================================================
# 3 - LIMPEZA SEGURA DE TEMPORARIOS
# ==========================================================

function Tarefa3 {

    Titulo "[3/11] LIMPEZA DE TEMPORARIOS"

    $limite = (Get-Date).AddDays(-$DIAS_LIMPEZA_TEMP)

    Info "Criterio: arquivos criados e alterados ha mais de $DIAS_LIMPEZA_TEMP dias."

    # Pastas candidatas: TEMP de quem executou, TEMP do usuario
    # logado (se for outra pessoa) e a pasta Temp do Windows.
    $candidatas = @(
        $env:TEMP,
        (Obter-PastaTempUsuario (Obter-UsuarioLogado)),
        "$env:SystemRoot\Temp"
    )

    # Remove vazios e repetidos (comparacao sem diferenciar maiusculas).
    $pastas = New-Object 'System.Collections.Generic.List[string]'

    foreach ($candidata in $candidatas) {
        if (-not $candidata) { continue }

        $normalizada = $candidata.TrimEnd('\')

        if ($pastas -notcontains $normalizada) {
            $pastas.Add($normalizada)
        }
    }

    foreach ($pasta in $pastas) {

        if (-not (Test-Path -LiteralPath $pasta)) {
            continue
        }

        $infoPasta = Get-Item -LiteralPath $pasta -Force

        if ($infoPasta.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            Aviso "$pasta e um atalho de pasta (juncao). Limpeza ignorada por seguranca."
            continue
        }

        Info "Analisando: $pasta"

        $removidos = 0
        $ignorados = 0
        $pastasRemovidas = 0

        try {
            # As datas das pastas sao lidas ANTES de apagar os arquivos:
            # apagar um arquivo atualiza a data de alteracao da pasta.
            $itens = @(Obter-ItensAntigos $pasta $limite)

            $arquivos = @($itens | Where-Object { -not $_.PSIsContainer })

            # Mais profundas primeiro, para que a pasta-mae ja esteja
            # vazia quando chegar a vez dela.
            $subpastas = @($itens |
                Where-Object { $_.PSIsContainer } |
                Sort-Object { $_.FullName.Length } -Descending)

            $processados = 0
            $relogioBarra = [Diagnostics.Stopwatch]::StartNew()
            $ultimaAtualizacao = -1000

            foreach ($arquivo in $arquivos) {

                # Atualiza a barra no maximo 4 vezes por segundo.
                # O Write-Progress e lento: chamado a cada arquivo,
                # deixaria a limpeza ate 4x mais demorada.
                if ($relogioBarra.ElapsedMilliseconds - $ultimaAtualizacao -ge 250) {
                    $ultimaAtualizacao = $relogioBarra.ElapsedMilliseconds

                    Write-Progress -Id 2 -Activity "Limpando $pasta" `
                        -Status "$processados de $($arquivos.Count) arquivos" `
                        -PercentComplete ([int]($processados / [math]::Max(1, $arquivos.Count) * 100))
                }

                $processados++

                try {
                    Remove-Item -LiteralPath $arquivo.FullName -Force -ErrorAction Stop
                    $removidos++
                }
                catch {
                    $ignorados++
                }
            }

            Write-Progress -Id 2 -Activity "Limpando $pasta" -Completed

            foreach ($subpasta in $subpastas) {
                try {
                    # Directory.Delete sem recursao FALHA se a pasta nao
                    # estiver vazia: nunca apaga conteudo por engano.
                    [IO.Directory]::Delete($subpasta.FullName, $false)
                    $pastasRemovidas++
                }
                catch { }
            }

            OK "Arquivos removidos: $removidos | Nao removidos (em uso ou sem permissao): $ignorados | Pastas vazias removidas: $pastasRemovidas"
        }
        catch {
            Aviso $_.Exception.Message
        }
    }

    Info "Prefetch, Windows Update, downloads e arquivos pessoais preservados."
}

# ==========================================================
# 4 - WINDOWS SEARCH
# ==========================================================

function Tarefa4 {

    Titulo "[4/11] WINDOWS SEARCH"

    try {
        $servico = Get-Service WSearch -ErrorAction Stop

        Info "Estado: $($servico.Status)"
        Info "Inicializacao: $($servico.StartType)"

        if ($servico.Status -eq "Running") {
            OK "Windows Search funcionando."
        }
        elseif ($servico.StartType -eq "Disabled") {
            Aviso "Windows Search esta desativado. Pode ter sido desligado pelo usuario ou por uma politica do sistema."
        }
        else {
            Info "Tentando iniciar o Windows Search..."

            Start-Service WSearch -ErrorAction Stop
            Start-Sleep -Seconds 2

            $servico.Refresh()

            if ($servico.Status -eq "Running") {
                OK "Windows Search iniciado."
            }
            else {
                Aviso "Windows Search nao permaneceu ativo."
            }
        }

        Info "Indice de pesquisa preservado."
    }
    catch {
        Aviso $_.Exception.Message
    }
}

# ==========================================================
# 5 - REDE E DNS
# ==========================================================

function Tarefa5 {

    Titulo "[5/11] DIAGNOSTICO DE REDE"

    try {
        $adaptadores = Get-NetIPConfiguration |
            Where-Object { $_.NetAdapter.Status -eq "Up" }

        foreach ($item in $adaptadores) {

            Info "Interface: $($item.InterfaceAlias)"

            if ($item.IPv4Address) {
                Info "IPv4: $(($item.IPv4Address.IPAddress) -join ', ')"
            }

            if ($item.IPv4DefaultGateway) {
                Info "Gateway: $(($item.IPv4DefaultGateway.NextHop) -join ', ')"
            }
        }
    }
    catch {
        Aviso $_.Exception.Message
    }

    [void](Executar-Comando "ipconfig.exe" @("/flushdns"))

    Info "Configuracoes de IP e gateway foram preservadas."
}

# ==========================================================
# 6 - DISM E SFC
# ==========================================================

function Tarefa6 {

    Titulo "[6/11] INTEGRIDADE DO WINDOWS"

    Info "Verificando imagem do Windows..."

    [void](Executar-Comando "dism.exe" @(
        "/Online",
        "/Cleanup-Image",
        "/CheckHealth"
    ))

    Info "Verificando arquivos protegidos do Windows..."

    # O sfc escreve em UTF-16 (Unicode).
    [void](Executar-Comando "sfc.exe" @("/verifyonly") ([Text.Encoding]::Unicode))

    Info "Esta etapa realiza diagnostico, sem reparo automatico."
}

# ==========================================================
# 7 - COMPONENTES DO WINDOWS
# ==========================================================

function Tarefa7 {

    Titulo "[7/11] LIMPEZA DE COMPONENTES"

    if (Testar-ReinicioPendente) {
        Aviso "Reinicio pendente. Limpeza de componentes ignorada."
        return
    }

    Info "Esta etapa pode levar varios minutos."

    [void](Executar-Comando "dism.exe" @(
        "/Online",
        "/Cleanup-Image",
        "/StartComponentCleanup"
    ))

    Info "Nao foi utilizado /ResetBase."
}

# ==========================================================
# 8 - OTIMIZAR SSD / HDD
# ==========================================================

function Tarefa8 {

    Titulo "[8/11] OTIMIZACAO DE ARMAZENAMENTO"

    Info "O Windows selecionara a otimizacao adequada ao disco."

    [void](Executar-Comando "defrag.exe" @(
        $env:SystemDrive,
        "/O"
    ))

    Info "Para SSD, o Windows utiliza a operacao apropriada."
}

# ==========================================================
# 9 - ANTIVIRUS E DISPOSITIVOS
# ==========================================================

function Tarefa9 {

    Titulo "[9/11] ANTIVIRUS E DISPOSITIVOS"

    try {
        if (Get-Command Get-MpComputerStatus -ErrorAction SilentlyContinue) {

            $defender = Get-MpComputerStatus

            Info "Defender ativo: $($defender.AntivirusEnabled)"
            Info "Protecao em tempo real: $($defender.RealTimeProtectionEnabled)"
            Info "Assinaturas: $($defender.AntivirusSignatureLastUpdated)"

            if ($defender.AntivirusEnabled -and -not $defender.RealTimeProtectionEnabled) {
                Aviso "Verifique a protecao em tempo real."
            }
        }
        else {
            Info "Microsoft Defender indisponivel ou outro antivirus instalado."
        }
    }
    catch {
        Aviso $_.Exception.Message
    }

    if (Testar-ReinicioPendente) {
        Aviso "Windows possui reinicializacao pendente."
    }

    # Dispositivos com problema no Gerenciador de Dispositivos
    # (driver ausente, com erro, sem recursos etc.). Somente leitura.
    try {
        $comProblema = @(Get-CimInstance Win32_PnPEntity -ErrorAction Stop |
            Where-Object { $_.ConfigManagerErrorCode -ne 0 })

        if ($comProblema.Count -eq 0) {
            OK "Nenhum dispositivo com problema de driver."
        }

        foreach ($dispositivo in $comProblema) {

            $nome = if ($dispositivo.Name) { $dispositivo.Name } else { $dispositivo.DeviceID }
            $codigo = $dispositivo.ConfigManagerErrorCode

            # 22 = desativado pelo usuario; 45 = desconectado.
            # Nao sao defeitos: apenas informa.
            if ($codigo -eq 22 -or $codigo -eq 45) {
                Info "Dispositivo desativado ou desconectado (codigo $codigo): $nome"
            }
            else {
                Aviso "Dispositivo com problema (codigo $codigo): $nome"
            }
        }
    }
    catch {
        Aviso "Nao foi possivel consultar os dispositivos: $($_.Exception.Message)"
    }
}

# ==========================================================
# 10 - ENERGIA E MONITORES
# ==========================================================

function Tarefa10 {

    Titulo "[10/11] ENERGIA E MONITORES"

    # Esta tarefa apenas LE informacoes.
    # Os ajustes ficam nas funcoes Ajuste-* abaixo e so sao
    # chamados pelo menu avancado, depois da confirmacao SIM.

    [void](Executar-Comando "powercfg.exe" @("/getactivescheme"))

    try {
        # Sem isto, com escala de tela acima de 100% o Windows informa
        # uma resolucao "reduzida" (ex.: 1536x864 em vez de 1920x1080).
        # Precisa ser chamado ANTES de carregar o Windows Forms.
        if (-not ('WinCare.Dpi' -as [type])) {
            Add-Type -Namespace WinCare -Name Dpi -MemberDefinition @'
[DllImport("user32.dll")]
public static extern bool SetProcessDPIAware();
'@
        }

        [void][WinCare.Dpi]::SetProcessDPIAware()

        Add-Type -AssemblyName System.Windows.Forms

        foreach ($tela in [System.Windows.Forms.Screen]::AllScreens) {

            Info "Monitor: $($tela.DeviceName)"
            Info "Resolucao: $($tela.Bounds.Width)x$($tela.Bounds.Height)"
            Info "Principal: $($tela.Primary)"
        }
    }
    catch {
        Aviso $_.Exception.Message
    }

    Info "Resolucao dos monitores preservada. Esta ferramenta nao altera a resolucao."
}

# ==========================================================
# AJUSTES AVANCADOS
# Cada ajuste e uma funcao separada. Nenhuma delas e chamada
# pelas rotinas normais (1 a 12): somente pelo menu avancado.
# ==========================================================

# Exporta o plano de energia ativo para a pasta de relatorios
# antes de qualquer alteracao. Devolve $false se nao conseguir:
# nesse caso o ajuste NAO e aplicado.
function Salvar-BackupEnergia {

    Info "Salvando copia do plano de energia atual..."

    try {
        $ErrorActionPreference = 'Continue'
        $saida = (& powercfg.exe /getactivescheme 2>&1) -join " "
        $ErrorActionPreference = 'Stop'

        # O texto depende do idioma do Windows; o GUID nao.
        if ($saida -notmatch '[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}') {
            Aviso "Nao foi possivel identificar o plano de energia ativo."
            return $false
        }

        $guid = $Matches[0]

        $arquivo = Join-Path $script:pastaRelatorioAtual (
            "$($ID_APP)_PlanoEnergia_$($env:COMPUTERNAME)_$(Get-Date -Format 'yyyyMMdd_HHmmss').pow"
        )

        if (-not (Executar-Comando "powercfg.exe" @("/export", $arquivo, $guid))) {
            # Nao deixa para tras um arquivo vazio ou incompleto.
            Remove-Item -LiteralPath $arquivo -Force -ErrorAction SilentlyContinue
            return $false
        }

        Info "Copia salva em: $arquivo"
        Info "Para restaurar: powercfg /import `"$arquivo`"  e depois  powercfg /setactive <GUID exibido>"
        return $true
    }
    catch {
        $ErrorActionPreference = 'Stop'
        Aviso "Falha ao salvar a copia do plano de energia: $($_.Exception.Message)"
        return $false
    }
}

function Concluir-Ajuste([bool[]]$resultados, [string]$mensagemSucesso) {

    if ($resultados -contains $false) {
        Aviso "O ajuste nao foi aplicado por completo. Veja as mensagens acima."
    }
    else {
        OK $mensagemSucesso
    }
}

function Ajuste-TelaNuncaDesliga {

    Titulo "AJUSTE: TELA NUNCA DESLIGA"

    if (-not (Salvar-BackupEnergia)) {
        Aviso "Ajuste cancelado: sem copia do plano de energia."
        return
    }

    $r = @(
        (Executar-Comando "powercfg.exe" @("/change","monitor-timeout-ac","0")),
        (Executar-Comando "powercfg.exe" @("/change","monitor-timeout-dc","0"))
    )

    Concluir-Ajuste $r "Desligamento de tela por inatividade desativado."
}

function Ajuste-DesativarSuspensao {

    Titulo "AJUSTE: DESATIVAR SUSPENSAO"

    if (-not (Salvar-BackupEnergia)) {
        Aviso "Ajuste cancelado: sem copia do plano de energia."
        return
    }

    $r = @(
        (Executar-Comando "powercfg.exe" @("/change","standby-timeout-ac","0")),
        (Executar-Comando "powercfg.exe" @("/change","standby-timeout-dc","0"))
    )

    Concluir-Ajuste $r "Suspensao por inatividade desativada."
}

function Ajuste-DesativarHibernacao {

    Titulo "AJUSTE: DESATIVAR HIBERNACAO"

    # A hibernacao e global, nao faz parte do plano de energia:
    # nao ha backup a fazer. Para desfazer: powercfg /hibernate on
    $r = @(Executar-Comando "powercfg.exe" @("/hibernate","off"))

    Concluir-Ajuste $r "Hibernacao desativada. A Inicializacao Rapida do Windows tambem foi desligada."
    Info "Para desfazer: powercfg /hibernate on"
}

function Ajuste-TampaNaoFazNada {

    Titulo "AJUSTE: TAMPA DO NOTEBOOK NAO FAZ NADA"

    if (-not (Salvar-BackupEnergia)) {
        Aviso "Ajuste cancelado: sem copia do plano de energia."
        return
    }

    $r = @(
        (Executar-Comando "powercfg.exe" @("/setacvalueindex","SCHEME_CURRENT","SUB_BUTTONS","LIDACTION","0")),
        (Executar-Comando "powercfg.exe" @("/setdcvalueindex","SCHEME_CURRENT","SUB_BUTTONS","LIDACTION","0")),
        (Executar-Comando "powercfg.exe" @("/setactive","SCHEME_CURRENT"))
    )

    Concluir-Ajuste $r "Fechar a tampa nao suspende mais o notebook."
}

function Ajuste-CpuMinima100 {

    Titulo "AJUSTE: CPU MINIMA 100% NA TOMADA"

    if (-not (Salvar-BackupEnergia)) {
        Aviso "Ajuste cancelado: sem copia do plano de energia."
        return
    }

    # Somente na tomada (AC). O valor na bateria nao e alterado.
    $r = @(
        (Executar-Comando "powercfg.exe" @("/setacvalueindex","SCHEME_CURRENT","SUB_PROCESSOR","PROCTHROTTLEMIN","100")),
        (Executar-Comando "powercfg.exe" @("/setactive","SCHEME_CURRENT"))
    )

    Concluir-Ajuste $r "Estado minimo do processador na tomada = 100%."
}

function Ajuste-ReescanearDispositivos {

    Titulo "AJUSTE: REESCANEAR DISPOSITIVOS"

    # pnputil /scan-devices existe a partir do Windows 10 2004 (build 19041).
    $build = [int](Get-CimInstance Win32_OperatingSystem).BuildNumber

    if ($build -lt 19041) {
        Aviso "Reescanear dispositivos requer Windows 10 versao 2004 ou mais recente (build atual: $build)."
        return
    }

    $r = @(Executar-Comando "pnputil.exe" @("/scan-devices"))

    Concluir-Ajuste $r "Reescaneamento de dispositivos concluido."
}

# ==========================================================
# 11 - EVENTOS RECENTES
# ==========================================================

function Tarefa11 {

    Titulo "[11/11] ERROS E EVENTOS CRITICOS RECENTES"

    # Niveis do Visualizador de Eventos: 1 = Critico, 2 = Erro.
    # O nivel 1 inclui, por exemplo, o Kernel-Power 41
    # (computador desligou sem desligar corretamente).

    try {
        $eventos = @(Get-WinEvent -FilterHashtable @{
            LogName = "System"
            Level = 1, 2
            StartTime = (Get-Date).AddDays(-$DIAS_EVENTOS)
        } -MaxEvents $MAX_EVENTOS -ErrorAction Stop)

        foreach ($evento in $eventos) {

            $mensagem = [string]$evento.Message
            $mensagem = $mensagem -replace "[\r\n]+", " "

            if ($mensagem.Length -gt 150) {
                $mensagem = $mensagem.Substring(0,150)
            }

            if ($evento.Level -eq 1) {
                Aviso "Evento critico $($evento.Id) - $($evento.ProviderName) em $($evento.TimeCreated)"
            }
            else {
                Info "[ERRO] Evento $($evento.Id) - $($evento.ProviderName) em $($evento.TimeCreated)"
            }

            Info "$mensagem"
        }

        if ($eventos.Count -eq 0) {
            OK "Nenhum erro ou evento critico encontrado no periodo."
        }
    }
    catch {
        # Get-WinEvent gera um erro quando nao ha nenhum evento.
        # Isso NAO e uma falha: apenas nao houve erros no periodo.
        if ($_.FullyQualifiedErrorId -like "NoMatchingEventsFound*") {
            OK "Nenhum erro ou evento critico encontrado no periodo."
        }
        else {
            Aviso "Nao foi possivel consultar os eventos: $($_.Exception.Message)"
        }
    }
}

# ==========================================================
# EXECUTOR DAS FUNCOES
# ==========================================================

function Executar-Manutencao([string[]]$tarefas, [string]$descricao) {

    try {
        Iniciar-Relatorio $descricao

        $nomesTarefas = @{
            "1" = "Inventario";             "2" = "Espaco em disco"
            "3" = "Limpeza de temporarios"; "4" = "Windows Search"
            "5" = "Rede e DNS";             "6" = "DISM e SFC"
            "7" = "Limpeza de componentes"; "8" = "Otimizacao de armazenamento"
            "9" = "Antivirus e drivers";    "10" = "Energia e monitores"
            "11" = "Eventos recentes"
        }

        $total = $tarefas.Count
        $indice = 0

        foreach ($tarefa in $tarefas) {

            $indice++

            # Barra geral no topo da tela (so quando ha varias etapas).
            # O Write-Progress nao entra no relatorio.
            if ($total -gt 1) {
                $nome = if ($nomesTarefas.ContainsKey($tarefa)) { $nomesTarefas[$tarefa] } else { $tarefa }

                Write-Progress -Id 1 -Activity "$NOME_APP - $descricao" `
                    -Status "Etapa $indice de $($total): $nome" `
                    -PercentComplete ([int](($indice - 1) / $total * 100))
            }

            $cronometro = [Diagnostics.Stopwatch]::StartNew()

            try {
                switch ($tarefa) {
                    "1" { Tarefa1 }
                    "2" { Tarefa2 }
                    "3" { Tarefa3 }
                    "4" { Tarefa4 }
                    "5" { Tarefa5 }
                    "6" { Tarefa6 }
                    "7" { Tarefa7 }
                    "8" { Tarefa8 }
                    "9" { Tarefa9 }
                    "10" { Tarefa10 }
                    "11" { Tarefa11 }

                    # Ajustes avancados (somente via menu avancado)
                    "ajuste-tela"        { Ajuste-TelaNuncaDesliga }
                    "ajuste-suspensao"   { Ajuste-DesativarSuspensao }
                    "ajuste-hibernacao"  { Ajuste-DesativarHibernacao }
                    "ajuste-tampa"       { Ajuste-TampaNaoFazNada }
                    "ajuste-cpu"         { Ajuste-CpuMinima100 }
                    "ajuste-dispositivos" { Ajuste-ReescanearDispositivos }

                    default { Aviso "Tarefa desconhecida: $tarefa" }
                }
            }
            catch {
                Aviso "Erro na etapa $tarefa : $($_.Exception.Message)"
            }

            $cronometro.Stop()
            Info ("Etapa {0} concluida em {1:hh\:mm\:ss}" -f $tarefa, $cronometro.Elapsed)
        }
    }
    catch {
        Write-Host "[ERRO] $($_.Exception.Message)" -ForegroundColor Red
    }
    finally {
        Write-Progress -Id 1 -Activity $NOME_APP -Completed

        if ($script:transcript) {
            Finalizar-Relatorio
        }
    }
}

# ==========================================================
# MENU AVANCADO
# ==========================================================

function Menu-Avancado {

    while ($true) {

        Clear-Host

        Write-Host "===================================================="
        Write-Host "        $($NOME_APP.ToUpperInvariant()) - AJUSTES AVANCADOS"
        Write-Host "===================================================="

        Write-Host " 1 - Tela nunca desliga"
        Write-Host " 2 - Desativar suspensao"
        Write-Host " 3 - Desativar hibernacao"
        Write-Host " 4 - Tampa do notebook nao faz nada"
        Write-Host " 5 - CPU minima 100% na tomada"
        Write-Host " 6 - Diagnosticar resolucao dos monitores"
        Write-Host " 7 - Reescanear dispositivos"
        Write-Host " 0 - Voltar"

        Write-Host "===================================================="

        $op = (Read-Host "Escolha").Trim()

        if ($op -eq "0") {
            return
        }

        # Opcao 6 apenas le informacoes: nao precisa de confirmacao.
        if ($op -eq "6") {
            Executar-Manutencao @("10") "Diagnostico de monitores"
            [void](Read-Host "ENTER para continuar")
            continue
        }

        # Cada opcao aponta para um ajuste e para o aviso mostrado
        # antes da confirmacao.
        $mapa = @{
            "1" = @{ Id = "ajuste-tela";         Nome = "Tela nunca desliga";            Backup = $true;  Risco = "Aumenta o consumo de energia." }
            "2" = @{ Id = "ajuste-suspensao";    Nome = "Desativar suspensao";           Backup = $true;  Risco = "Notebooks gastam mais bateria." }
            "3" = @{ Id = "ajuste-hibernacao";   Nome = "Desativar hibernacao";          Backup = $false; Risco = "Desliga tambem a Inicializacao Rapida. Em notebooks, perde a protecao quando a bateria acaba." }
            "4" = @{ Id = "ajuste-tampa";        Nome = "Tampa do notebook nao faz nada"; Backup = $true;  Risco = "O notebook pode esquentar se for guardado ligado na mochila." }
            "5" = @{ Id = "ajuste-cpu";          Nome = "CPU minima 100% na tomada";     Backup = $true;  Risco = "Mais calor, ruido e consumo de energia. O valor na bateria nao e alterado." }
            "7" = @{ Id = "ajuste-dispositivos"; Nome = "Reescanear dispositivos";       Backup = $false; Risco = "Requer Windows 10 versao 2004 ou mais recente." }
        }

        if (-not $mapa.ContainsKey($op)) {
            Write-Host "Opcao invalida."
            Start-Sleep -Seconds 1
            continue
        }

        $ajuste = $mapa[$op]

        Write-Host ""
        Write-Host "AJUSTE: $($ajuste.Nome)" -ForegroundColor Cyan
        Write-Host "ATENCAO: Este ajuste altera configuracoes do Windows." -ForegroundColor Yellow
        Write-Host "Risco: $($ajuste.Risco)" -ForegroundColor Yellow

        if ($ajuste.Backup) {
            Write-Host "Uma copia do plano de energia atual sera salva na pasta de relatorios antes do ajuste."
        }

        $confirmacao = (Read-Host "Digite SIM para confirmar").Trim()

        if ($confirmacao.ToUpperInvariant() -ne "SIM") {
            continue
        }

        Executar-Manutencao @($ajuste.Id) "Ajuste avancado - $($ajuste.Nome)"

        [void](Read-Host "ENTER para continuar")
    }
}

# ==========================================================
# MENU PRINCIPAL
# ==========================================================

function Mostrar-Menu {

    Clear-Host

    Write-Host "===========================================================" -ForegroundColor Green
    Write-Host "                 $($NOME_APP.ToUpperInvariant())  v$VERSAO_APP" -ForegroundColor Green
    Write-Host "              MANUTENCAO PREVENTIVA DO WINDOWS" -ForegroundColor Green
    Write-Host "===========================================================" -ForegroundColor Green

    Write-Host ""
    Write-Host " 1  - Inventario e memoria RAM"
    Write-Host " 2  - Verificar espaco em disco"
    Write-Host " 3  - Limpeza de arquivos temporarios"
    Write-Host " 4  - Diagnostico do Windows Search"
    Write-Host " 5  - Rede e limpeza de DNS"
    Write-Host " 6  - DISM e SFC"
    Write-Host " 7  - Limpeza de componentes Windows"
    Write-Host " 8  - Otimizacao SSD / HDD"
    Write-Host " 9  - Antivirus e drivers"
    Write-Host " 10 - Energia e monitores"
    Write-Host " 11 - Erros recentes do Windows"

    Write-Host ""
    Write-Host "-----------------------------------------------------------"

    Write-Host " 12 - EXECUTAR TODAS AS MANUTENCOES" -ForegroundColor Green
    Write-Host " 13 - AJUSTES AVANCADOS" -ForegroundColor Yellow
    Write-Host " 14 - ABRIR RELATORIOS TXT"
    Write-Host "  0 - SAIR"

    Write-Host "-----------------------------------------------------------"
}

# ==========================================================
# VERIFICAR ADMINISTRADOR
# ==========================================================

$identidade = [Security.Principal.WindowsIdentity]::GetCurrent()

$principal = New-Object Security.Principal.WindowsPrincipal($identidade)

if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {

    Write-Host "[ERRO] Execute como administrador (use o arquivo Iniciar.bat)." -ForegroundColor Red

    exit 1
}

$Host.UI.RawUI.WindowTitle = "$NOME_APP $VERSAO_APP"

# ==========================================================
# LOOP PRINCIPAL
# ==========================================================

while ($true) {

    Mostrar-Menu

    $opcao = (Read-Host "Escolha uma opcao").Trim()

    if ($opcao -eq "0") {
        break
    }

    if ($opcao -match "^(?:[1-9]|10|11)$") {

        Executar-Manutencao @($opcao) "Rotina $opcao"
    }
    elseif ($opcao -eq "12") {

        Executar-Manutencao @(
            "1","2","3","4","5","6","7","8","9","10","11"
        ) "Manutencao completa"
    }
    elseif ($opcao -eq "13") {

        Menu-Avancado
        continue
    }
    elseif ($opcao -eq "14") {

        $pasta = $PASTA_RELATORIOS

        if (-not (Test-Path -LiteralPath $pasta)) {
            $pasta = $PASTA_RELATORIOS_RESERVA
        }

        if (Test-Path -LiteralPath $pasta) {
            Start-Process explorer.exe -ArgumentList @($pasta)
        }
        else {
            Write-Host "Nenhum relatorio encontrado."
        }
    }
    else {
        Write-Host "Opcao invalida." -ForegroundColor Yellow
    }

    [void](Read-Host "Pressione ENTER para voltar ao menu")
}

exit 0

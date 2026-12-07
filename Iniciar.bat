@echo off
setlocal EnableExtensions DisableDelayedExpansion
title WinCare Toolkit
color 0A

:: ==========================================================
:: WINCARE TOOLKIT - INICIALIZADOR
:: Windows 10 e Windows 11
::
:: Este arquivo apenas:
::   1. verifica se o PowerShell existe;
::   2. pede permissao de administrador;
::   3. executa src\WinCareToolkit.ps1.
:: Todo o codigo da ferramenta fica no arquivo .ps1.
:: ==========================================================

set "WC_SELF=%~f0"
set "WC_SCRIPT=%~dp0src\WinCareToolkit.ps1"

cls
echo ==========================================================
echo                 WINCARE TOOLKIT
echo ==========================================================
echo.

:: ==========================================================
:: VERIFICAR SCRIPT E POWERSHELL
:: ==========================================================

if not exist "%WC_SCRIPT%" (
    echo [ERRO] Arquivo nao encontrado: "%WC_SCRIPT%"
    echo Mantenha a pasta src ao lado deste arquivo.
    goto ERRO
)

where powershell.exe >nul 2>&1

if errorlevel 1 (
    echo [ERRO] PowerShell nao encontrado.
    goto ERRO
)

:: ==========================================================
:: SOLICITAR ADMINISTRADOR
:: ==========================================================

fltmc >nul 2>&1

if errorlevel 1 (
    echo [INFO] Solicitando permissao de administrador...

    powershell.exe -NoProfile -Command "try { $q=[char]34; $a='/d /c '+$q+$q+$env:WC_SELF+$q+$q; Start-Process -FilePath $env:ComSpec -ArgumentList $a -Verb RunAs -ErrorAction Stop } catch { Write-Host $_.Exception.Message; exit 1 }"

    if errorlevel 1 goto ERRO

    exit /b 0
)

:: ==========================================================
:: EXECUTAR FERRAMENTA
:: ==========================================================

echo [OK] Iniciando...
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%WC_SCRIPT%"

set "RESULTADO=%ERRORLEVEL%"

echo.
echo Processo encerrado.
pause

endlocal & exit /b %RESULTADO%

:ERRO

echo.
echo [ERRO] Nao foi possivel iniciar o WinCare Toolkit.
echo Verifique as permissoes e mensagens acima.
echo.
pause

endlocal
exit /b 1

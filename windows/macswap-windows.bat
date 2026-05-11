@echo off
setlocal
title macswap

rem ============================================================
rem  macswap (Windows) - troca o MAC da Wi-Fi via PowerShell.
rem  Plug-and-play: duplo clique para executar.
rem  Pre-requisito: macswap-windows.ps1 na MESMA pasta.
rem ============================================================

set "HERE=%~dp0"
set "PS1=%HERE%macswap-windows.ps1"

if not exist "%PS1%" (
    echo [!] arquivo nao encontrado:
    echo     %PS1%
    echo.
    echo Baixe macswap-windows.ps1 para a mesma pasta e tente de novo.
    echo.
    pause
    exit /b 1
)

rem ---------- self-unblock (remove Mark of the Web) ----------
powershell -NoProfile -Command "Unblock-File -Path '%~f0' -ErrorAction SilentlyContinue; Unblock-File -Path '%PS1%' -ErrorAction SilentlyContinue" >nul 2>&1

rem ---------- self-elevate (UAC) ----------
rem  Obs.: Start-Process rejeita -ArgumentList vazio, entao so passamos
rem  args quando realmente existem (caso tipico do duplo-clique: sem args).
net session >nul 2>&1
if errorlevel 1 (
    echo [i] solicitando privilegios de Administrador...
    if "%~1"=="" (
        powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    ) else (
        powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs"
    )
    exit /b
)

rem ---------- executa o PowerShell ----------
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
set RC=%ERRORLEVEL%

echo.
echo Pressione qualquer tecla para fechar...
pause >nul
exit /b %RC%

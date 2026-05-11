@echo off
setlocal DisableDelayedExpansion
title macswap
color 0A

REM ============================================================
REM  macswap (Windows) - troca o MAC da Wi-Fi via registro do driver.
REM  Plug-and-play: self-elevate (UAC) + PowerShell embutido.
REM  Duplo clique e pronto.
REM ============================================================

REM ---------- self-elevate ----------
net session >nul 2>&1
if errorlevel 1 (
    echo [i] solicitando privilegios de Administrador...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs"
    exit /b
)

REM ---------- monta o .ps1 temporario ----------
set "PS=%TEMP%\macswap_%RANDOM%%RANDOM%.ps1"

>  "%PS%" echo $ErrorActionPreference = 'Stop'
>> "%PS%" echo function Get-RandomMac ^{
>> "%PS%" echo   $b = New-Object byte[] 6
>> "%PS%" echo   [Security.Cryptography.RandomNumberGenerator]::Create^(^).GetBytes^($b^)
>> "%PS%" echo   $b[0] = ^($b[0] -band 0xFC^) -bor 0x02
>> "%PS%" echo   return ^($b ^| ForEach-Object ^{ $_.ToString^('X2'^) ^}^) -join ':'
>> "%PS%" echo ^}
>> "%PS%" echo function Get-WifiAdapter ^{
>> "%PS%" echo   $c = Get-NetAdapter -Physical ^| Where-Object ^{
>> "%PS%" echo     $_.NdisPhysicalMedium -eq 9 -or
>> "%PS%" echo     $_.PhysicalMediaType -like '*802.11*' -or
>> "%PS%" echo     $_.InterfaceDescription -match 'Wi-?Fi^|Wireless'
>> "%PS%" echo   ^}
>> "%PS%" echo   if ^(-not $c^) ^{ throw 'Nenhum adaptador Wi-Fi encontrado.' ^}
>> "%PS%" echo   return ^($c ^| Sort-Object @^{e=^{$_.Status -eq ''Up''^};desc=$true^} ^| Select-Object -First 1^)
>> "%PS%" echo ^}
>> "%PS%" echo $adapter = Get-WifiAdapter
>> "%PS%" echo $current = $adapter.MacAddress
>> "%PS%" echo Write-Host ^("[i] interface: " + $adapter.Name^)
>> "%PS%" echo Write-Host ^("[i] MAC atual: " + $current^)
>> "%PS%" echo $stateDir  = Join-Path $env:USERPROFILE '.macswap'
>> "%PS%" echo $stateFile = Join-Path $stateDir 'original_macs.json'
>> "%PS%" echo if ^(-not ^(Test-Path $stateDir^)^) ^{ New-Item -Path $stateDir -ItemType Directory -Force ^| Out-Null ^}
>> "%PS%" echo $data = @^{^}
>> "%PS%" echo if ^(Test-Path $stateFile^) ^{ try ^{ $data = Get-Content $stateFile -Raw ^| ConvertFrom-Json -AsHashtable ^} catch ^{ $data = @^{^} ^} ^}
>> "%PS%" echo if ^(-not $data.ContainsKey^($adapter.Name^)^) ^{ $data[$adapter.Name] = $current; $data ^| ConvertTo-Json ^| Set-Content -Path $stateFile -Encoding UTF8 ^}
>> "%PS%" echo $target = Get-RandomMac
>> "%PS%" echo $raw    = $target.Replace^(':',''^)
>> "%PS%" echo Write-Host ^("[+] aplicando: " + $target^)
>> "%PS%" echo $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}'
>> "%PS%" echo $keyPath = $null
>> "%PS%" echo Get-ChildItem $base -ErrorAction SilentlyContinue ^| ForEach-Object ^{
>> "%PS%" echo   $p = Get-ItemProperty -Path $_.PsPath -ErrorAction SilentlyContinue
>> "%PS%" echo   if ^($p.NetCfgInstanceId -and $adapter.InterfaceGuid -like ^("*" + $p.NetCfgInstanceId + "*"^)^) ^{ $keyPath = $_.PsPath ^}
>> "%PS%" echo ^}
>> "%PS%" echo if ^(-not $keyPath^) ^{ throw 'Nao localizei a chave do driver no registro.' ^}
>> "%PS%" echo Set-ItemProperty -Path $keyPath -Name 'NetworkAddress' -Value $raw
>> "%PS%" echo Disable-NetAdapter -Name $adapter.Name -Confirm:$false
>> "%PS%" echo Start-Sleep -Seconds 2
>> "%PS%" echo Enable-NetAdapter  -Name $adapter.Name -Confirm:$false
>> "%PS%" echo Start-Sleep -Seconds 3
>> "%PS%" echo $new = ^(Get-NetAdapter -Name $adapter.Name^).MacAddress
>> "%PS%" echo Write-Host ^("[=] MAC agora: " + $new^)
>> "%PS%" echo $newRaw = $new.Replace^('-',''^).Replace^(':',''^).ToUpper^(^)
>> "%PS%" echo if ^($newRaw -ne $raw.ToUpper^(^)^) ^{ Write-Warning 'Driver rejeitou o MAC pedido. Tente outro valor.'; exit 1 ^}
>> "%PS%" echo Write-Host '[OK] reconecte ao Wi-Fi e refaca o portal.' -ForegroundColor Green

REM ---------- executa ----------
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS%"
set RC=%ERRORLEVEL%
del /q "%PS%" >nul 2>&1

echo.
echo Pressione qualquer tecla para fechar...
pause >nul
exit /b %RC%

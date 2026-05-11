# macswap (Windows) - troca o MAC do adaptador Wi-Fi.
# Pode ser chamado pelo macswap-windows.bat (recomendado) ou diretamente:
#   powershell -ExecutionPolicy Bypass -File macswap-windows.ps1
#
# Argumentos:
#   -Iface <nome>     interface explicita (ex.: "Wi-Fi")
#   -Mac <AA:BB:..>   MAC especifico
#   -Show             so mostra o MAC atual
#   -Restore          restaura o MAC original salvo

[CmdletBinding()]
param(
    [string]$Iface,
    [string]$Mac,
    [switch]$Show,
    [switch]$Restore
)

$ErrorActionPreference = 'Stop'

# ----- self-elevate (caso seja chamado direto, sem o .bat) -----
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "[i] solicitando privilegios de Administrador..." -ForegroundColor Yellow
    $argList = @('-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$PSCommandPath`"")
    if ($Iface)   { $argList += @('-Iface', $Iface) }
    if ($Mac)     { $argList += @('-Mac',   $Mac) }
    if ($Show)    { $argList += '-Show' }
    if ($Restore) { $argList += '-Restore' }
    Start-Process powershell -ArgumentList $argList -Verb RunAs
    exit
}

# ----- estado persistido -----
$stateDir  = Join-Path $env:USERPROFILE '.macswap'
$stateFile = Join-Path $stateDir 'original_macs.json'

# ----- helpers -----
function New-RandomMac {
    $bytes = New-Object byte[] 6
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    # locally-administered (bit 1 = 1) + unicast (bit 0 = 0)
    $bytes[0] = ($bytes[0] -band 0xFC) -bor 0x02
    return (($bytes | ForEach-Object { $_.ToString('X2') }) -join ':')
}

function Get-WifiAdapter {
    param([string]$Name)
    if ($Name) {
        return Get-NetAdapter -Name $Name -ErrorAction Stop
    }
    $candidates = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object {
        $_.NdisPhysicalMedium -eq 9 -or
        $_.PhysicalMediaType -like '*802.11*' -or
        $_.InterfaceDescription -match 'Wi-?Fi|Wireless|WLAN'
    }
    if (-not $candidates) { throw "Nenhum adaptador Wi-Fi encontrado. Use -Iface 'nome'." }
    return ($candidates |
        Sort-Object @{Expression = { $_.Status -eq 'Up' }; Descending = $true} |
        Select-Object -First 1)
}

function Save-OriginalMac {
    param([string]$Name, [string]$Original)
    if (-not (Test-Path $stateDir)) {
        New-Item -Path $stateDir -ItemType Directory -Force | Out-Null
    }
    $data = @{}
    if (Test-Path $stateFile) {
        try {
            $obj = Get-Content $stateFile -Raw | ConvertFrom-Json
            $obj.PSObject.Properties | ForEach-Object { $data[$_.Name] = $_.Value }
        } catch {
            $data = @{}
        }
    }
    if (-not $data.ContainsKey($Name)) {
        $data[$Name] = $Original
        ($data | ConvertTo-Json) | Set-Content -Path $stateFile -Encoding UTF8
    }
}

function Get-StoredOriginalMac {
    param([string]$Name)
    if (-not (Test-Path $stateFile)) { return $null }
    try {
        $obj = Get-Content $stateFile -Raw | ConvertFrom-Json
        return $obj.$Name
    } catch {
        return $null
    }
}

function Format-Mac {
    param([string]$Raw)
    $clean = ($Raw -replace '[^0-9A-Fa-f]', '').ToUpper()
    if ($clean.Length -ne 12) { throw "MAC invalido: $Raw" }
    return (0..5 | ForEach-Object { $clean.Substring($_ * 2, 2) }) -join ':'
}

function Set-AdapterMac {
    param($Adapter, [string]$RawMac)

    # 1) Tenta a API suportada (Set-NetAdapterAdvancedProperty).
    #    So funciona se o driver expoe NetworkAddress como propriedade avancada.
    $applied = $false
    try {
        $prop = Get-NetAdapterAdvancedProperty -Name $Adapter.Name `
            -RegistryKeyword 'NetworkAddress' -ErrorAction SilentlyContinue
        if ($prop) {
            Set-NetAdapterAdvancedProperty -Name $Adapter.Name `
                -RegistryKeyword 'NetworkAddress' `
                -RegistryValue $RawMac -NoRestart -ErrorAction Stop
            $applied = $true
        }
    } catch {
        $applied = $false
    }

    # 2) Fallback: editar diretamente a chave do driver no registro.
    if (-not $applied) {
        $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}'
        $keyPath = $null
        Get-ChildItem $base -ErrorAction SilentlyContinue | ForEach-Object {
            $p = Get-ItemProperty -Path $_.PsPath -ErrorAction SilentlyContinue
            if ($p.NetCfgInstanceId -and
                $Adapter.InterfaceGuid -like "*$($p.NetCfgInstanceId)*") {
                $keyPath = $_.PsPath
            }
        }
        if (-not $keyPath) {
            throw "Nao localizei a chave do driver no registro."
        }
        Set-ItemProperty -Path $keyPath -Name 'NetworkAddress' -Value $RawMac -Type String
    }

    # 3) Reinicia o adaptador para o novo MAC entrar em vigor.
    Disable-NetAdapter -Name $Adapter.Name -Confirm:$false
    Start-Sleep -Seconds 2
    Enable-NetAdapter -Name $Adapter.Name -Confirm:$false
    Start-Sleep -Seconds 3
}

# ----- main -----
try {
    $adapter = Get-WifiAdapter -Name $Iface
    $current = $adapter.MacAddress
    Write-Host "[i] interface: $($adapter.Name)"          -ForegroundColor Cyan
    Write-Host "[i] MAC atual: $current"                  -ForegroundColor Cyan

    if ($Show) { exit 0 }

    if ($Restore) {
        $target = Get-StoredOriginalMac -Name $adapter.Name
        if (-not $target) {
            Write-Host "[!] nenhum MAC original salvo para $($adapter.Name)." -ForegroundColor Red
            exit 1
        }
    } elseif ($Mac) {
        $target = Format-Mac -Raw $Mac
    } else {
        $target = New-RandomMac
    }

    Save-OriginalMac -Name $adapter.Name -Original $current

    $rawTarget  = ($target  -replace '[:-]', '').ToUpper()
    $rawCurrent = ($current -replace '[:-]', '').ToUpper()

    if ($rawTarget -eq $rawCurrent) {
        Write-Host "[i] MAC alvo igual ao atual - nada a fazer."
        exit 0
    }

    Write-Host "[+] aplicando: $target" -ForegroundColor Yellow
    Set-AdapterMac -Adapter $adapter -RawMac $rawTarget

    $newMac = (Get-NetAdapter -Name $adapter.Name).MacAddress
    Write-Host "[=] MAC agora: $newMac" -ForegroundColor Cyan

    $rawNew = ($newMac -replace '[:-]', '').ToUpper()
    if ($rawNew -ne $rawTarget) {
        Write-Host "[!] driver rejeitou o MAC pedido." -ForegroundColor Red
        Write-Host "    Rode de novo: cada execucao gera um valor diferente."
        exit 1
    }

    Write-Host "[OK] reconecte ao Wi-Fi e refaca o portal." -ForegroundColor Green
    exit 0
}
catch {
    Write-Host "[!] erro: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

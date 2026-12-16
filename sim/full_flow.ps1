# Fluxo completo da verificacao UVM a partir do Windows (plano de verificacao, secao 14.5).
# Chama "make -C sim full" na distro WSL com o Xcelium e o IMC (cademics-novo).
# O PowerShell 5.1 quebra aspas com espaco dentro de "bash -lc '...'", entao o
# caminho do projeto vai por --cd e o make roda com -C sim.
#
# Uso:  powershell -ExecutionPolicy Bypass -File sim\full_flow.ps1 [-NewSeeds 5] [-OpenImc]
param(
    [int]$NewSeeds = 5,
    [switch]$OpenImc,
    [string]$Distro = "cademics-novo"
)
$root = Split-Path -Parent $PSScriptRoot
$open = if ($OpenImc) { 1 } else { 0 }
wsl -d $Distro --cd "$root" -- bash -lc "make -C sim full NEW_SEEDS=$NewSeeds OPEN_IMC=$open"
exit $LASTEXITCODE

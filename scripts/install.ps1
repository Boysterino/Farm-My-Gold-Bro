<#
.SYNOPSIS
    Lenker GoldFarmTracker fra repoet inn i AddOns-mappa til WoW: Forever.

.DESCRIPTION
    Lager en directory junction (krever ikke administrator) fra
    <AddOns>\GoldFarmTracker til <repo>\GoldFarmTracker. Etter det holder det
    med /reload i spillet for å få med endringer.

    Finnes det allerede en vanlig mappe (f.eks. en gammel kopi), blir den
    omdøpt til GoldFarmTracker.backup-<tid> i stedet for å slettes.

.PARAMETER WowPath
    Rotmappa til WoW. Standard: C:\Program Files (x86)\World of Warcraft

.PARAMETER Uninstall
    Fjern lenken igjen (rører ikke filene i repoet).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\install.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\install.ps1 -WowPath "D:\Games\World of Warcraft"
#>
param(
    [string]$WowPath = "C:\Program Files (x86)\World of Warcraft",
    [switch]$Uninstall
)

$ErrorActionPreference = "Stop"

$source = Join-Path (Split-Path $PSScriptRoot -Parent) "GoldFarmTracker"
$addons = Join-Path $WowPath "_forever_\Interface\AddOns"
$target = Join-Path $addons "GoldFarmTracker"

if (-not (Test-Path (Join-Path $source "GoldFarmTracker.toc"))) {
    throw "Fant ikke $source\GoldFarmTracker.toc - kjør scriptet fra repoet."
}
if (-not (Test-Path $addons)) {
    throw "Fant ikke AddOns-mappa: $addons (bruk -WowPath)."
}

$existing = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
$isLink = $existing -and ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint)

if ($Uninstall) {
    if ($isLink) {
        # Fjerner bare lenken, ikke innholdet i repoet.
        $existing.Delete()
        Write-Host "Fjernet lenken $target"
    } else {
        Write-Host "Ingen lenke å fjerne i $target"
    }
    return
}

if ($isLink) {
    # PowerShell 5.1 gir Target som en liste, 7 som en streng.
    $current = @($existing.Target)[0]
    if ($current -and ((Resolve-Path $current).Path -eq (Resolve-Path $source).Path)) {
        Write-Host "Allerede installert: $target -> $source"
        return
    }
    $existing.Delete()
} elseif ($existing) {
    $backup = "$target.backup-$(Get-Date -Format yyyyMMdd-HHmmss)"
    Rename-Item -LiteralPath $target -NewName (Split-Path $backup -Leaf)
    Write-Host "Flyttet gammel mappe til $backup"
}

New-Item -ItemType Junction -Path $target -Target $source | Out-Null
Write-Host "Installert: $target -> $source"
Write-Host "Start WoW (eller skriv /reload) for å laste addonen."

<#
.SYNOPSIS
    Packs the PNGs in packaging/icon/png into halcyon.ico and copies the web icons into wwwroot.

.DESCRIPTION
    The PNGs are rendered from halcyon-icon.svg (48 px and up) and halcyon-icon-small.svg (32 px and
    below, simplified so it stays readable). Re-render them with any SVG tool at the same sizes and
    names (icon-16.png … icon-256.png) after changing the artwork, then run this script.
    ICO entries are stored as PNG, which Windows Vista and later support.
#>
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = foreach ($s in $sizes) {
    $path = Join-Path $here "png/icon-$s.png"
    if (-not (Test-Path $path)) { throw "Missing $path" }
    [pscustomobject]@{ Size = $s; Bytes = [System.IO.File]::ReadAllBytes($path) }
}

$ms = [System.IO.MemoryStream]::new()
$w = [System.IO.BinaryWriter]::new($ms)
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$pngs.Count)   # ICONDIR: reserved, type=icon, count
$offset = 6 + 16 * $pngs.Count
foreach ($p in $pngs) {                                                    # ICONDIRENTRY per image
    $dim = if ($p.Size -ge 256) { 0 } else { $p.Size }                     # 0 means 256
    $w.Write([byte]$dim); $w.Write([byte]$dim); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]$p.Bytes.Length); $w.Write([uint32]$offset)
    $offset += $p.Bytes.Length
}
foreach ($p in $pngs) { $w.Write($p.Bytes) }
$w.Flush()

$ico = Join-Path $here 'halcyon.ico'
[System.IO.File]::WriteAllBytes($ico, $ms.ToArray())
Write-Host "Wrote $ico ($([math]::Round($ms.Length / 1KB)) KB)"

# Web icons: favicon (browser tab) and the touch icon (bookmarks / home screen).
$wwwroot = Join-Path $here '../../src/Halcyon.Web/wwwroot'
Copy-Item $ico (Join-Path $wwwroot 'favicon.ico') -Force
Copy-Item (Join-Path $here 'png/icon-256.png') (Join-Path $wwwroot 'apple-touch-icon.png') -Force
Write-Host "Copied favicon.ico and apple-touch-icon.png to $((Resolve-Path $wwwroot).Path)"

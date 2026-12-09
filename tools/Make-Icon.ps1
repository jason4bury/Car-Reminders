<#
.SYNOPSIS
    Draws Car Reminders' icon: a white car with a small bell, on a solid rounded tile in the app's colour.

.DESCRIPTION
    Writes assets\Car-Reminders.ico (16, 20, 24, 32, 40, 48, 64 and 256 pixels, each drawn at its
    own size so small ones stay sharp) and assets\Car-Reminders.png (256 pixels, for the README and
    About box). The tile fills the whole square, so the taskbar icon is full size and solid. Run it again
    with -Colour when the app's colour changes ($script:AccentColour in src\Car-Reminders.ps1).

.EXAMPLE
    .\tools\Make-Icon.ps1 -Colour '#475569'

.NOTES
    Copyright (c) 2026 Jason Rhodes - MIT licence (see LICENSE)
#>

#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidatePattern('^#[0-9A-Fa-f]{6}$')][string]$Colour = '#475569',
    [string]$OutDir
)

$ErrorActionPreference = 'Stop'
if (-not $OutDir) { $OutDir = Join-Path (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)) 'assets' }
Add-Type -AssemblyName System.Drawing

function New-RoundRect([single]$X, [single]$Y, [single]$W, [single]$H, [single]$R) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    if ($R -le 0.5) { $p.AddRectangle((New-Object Drawing.RectangleF $X, $Y, $W, $H)); return $p }
    $d = 2 * $R
    $p.AddArc($X, $Y, $d, $d, 180, 90); $p.AddArc($X + $W - $d, $Y, $d, $d, 270, 90)
    $p.AddArc($X + $W - $d, $Y + $H - $d, $d, $d, 0, 90); $p.AddArc($X, $Y + $H - $d, $d, $d, 90, 90); $p.CloseFigure()
    return $p
}

function New-IconImage([int]$Size) {
    $bmp = New-Object Drawing.Bitmap $Size, $Size, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
    $g.Clear([Drawing.Color]::Transparent)
    $s = [single]$Size
    $base = [Drawing.ColorTranslator]::FromHtml($Colour)
    $top  = [Drawing.Color]::FromArgb(255, [Math]::Min(255, $base.R + 28), [Math]::Min(255, $base.G + 28), [Math]::Min(255, $base.B + 28))
    $dark = [Drawing.Color]::FromArgb(255, [int]($base.R * 0.62), [int]($base.G * 0.62), [int]($base.B * 0.62))

    # The tile: the whole square, rounded corners (less rounded when tiny, so the corners stay filled).
    $r = if ($Size -le 24) { $s * 0.16 } else { $s * 0.2 }
    $tile = New-RoundRect 0 0 $s $s $r
    $brush = New-Object Drawing.Drawing2D.LinearGradientBrush (New-Object Drawing.RectangleF 0, 0, $s, $s), $top, $base, 90.0
    $g.FillPath($brush, $tile)

    $white = [Drawing.Brushes]::White
    $darkBrush = New-Object Drawing.SolidBrush $dark
    $tiny = $Size -le 20

    # The car, side on: a white body and cabin, dark wheels with white hubs.
    $bx = $s * 0.10; $bw = $s * 0.80; $by = $s * 0.50; $bh = $s * 0.20
    if ($tiny) { $bx = $s * 0.05; $bw = $s * 0.90; $by = $s * 0.46; $bh = $s * 0.24 }
    $body = New-RoundRect $bx $by $bw $bh ([single]($bh * 0.38))
    $g.FillPath($white, $body)
    # Cabin: a rounded trapezoid on top of the body.
    $cy = $s * 0.30; if ($tiny) { $cy = $s * 0.24 }
    $cab = New-Object Drawing.Drawing2D.GraphicsPath
    $cab.AddPolygon([Drawing.PointF[]]@(
        (New-Object Drawing.PointF ($bx + $bw * 0.20), ($by + 1)),
        (New-Object Drawing.PointF ($bx + $bw * 0.33), $cy),
        (New-Object Drawing.PointF ($bx + $bw * 0.68), $cy),
        (New-Object Drawing.PointF ($bx + $bw * 0.84), ($by + 1))))
    $g.FillPath($white, $cab)
    if (-not $tiny) {
        # Windows in the tile's colour, split by a pillar.
        $wy = $cy + $s * 0.035; $wb = $by - $s * 0.005
        $win1 = [Drawing.PointF[]]@((New-Object Drawing.PointF ($bx + $bw * 0.27), $wb), (New-Object Drawing.PointF ($bx + $bw * 0.36), $wy), (New-Object Drawing.PointF ($bx + $bw * 0.49), $wy), (New-Object Drawing.PointF ($bx + $bw * 0.49), $wb))
        $win2 = [Drawing.PointF[]]@((New-Object Drawing.PointF ($bx + $bw * 0.53), $wb), (New-Object Drawing.PointF ($bx + $bw * 0.53), $wy), (New-Object Drawing.PointF ($bx + $bw * 0.66), $wy), (New-Object Drawing.PointF ($bx + $bw * 0.77), $wb))
        $winBrush = New-Object Drawing.SolidBrush $base
        $g.FillPolygon($winBrush, $win1); $g.FillPolygon($winBrush, $win2)
    }
    # Wheels.
    $wr = $s * 0.10; if ($tiny) { $wr = $s * 0.13 }
    $wcy = $by + $bh
    foreach ($wx in @(($bx + $bw * 0.25), ($bx + $bw * 0.75))) {
        $edge = [single][Math]::Max(1, $s * 0.03)
        $g.FillEllipse($white, [single]($wx - $wr - $edge), [single]($wcy - $wr - $edge), [single](2 * ($wr + $edge)), [single](2 * ($wr + $edge)))
        $g.FillEllipse($darkBrush, [single]($wx - $wr), [single]($wcy - $wr), [single](2 * $wr), [single](2 * $wr))
        if (-not $tiny) { $hr = $wr * 0.42; $g.FillEllipse($white, [single]($wx - $hr), [single]($wcy - $hr), [single](2 * $hr), [single](2 * $hr)) }
    }
    if ($Size -ge 32) {
        # A small white bell top right: it's a reminder.
        $bs = $s * 0.20; $bcx = $s * 0.80; $bcy = $s * 0.17
        $bell = New-Object Drawing.Drawing2D.GraphicsPath
        $bell.AddArc([single]($bcx - $bs * 0.36), [single]($bcy - $bs * 0.42), [single]($bs * 0.72), [single]($bs * 0.72), 180, 180)
        $bell.AddLine([single]($bcx + $bs * 0.36), [single]($bcy - $bs * 0.06), [single]($bcx + $bs * 0.50), [single]($bcy + $bs * 0.32))
        $bell.AddLine([single]($bcx - $bs * 0.50), [single]($bcy + $bs * 0.32), [single]($bcx - $bs * 0.36), [single]($bcy - $bs * 0.06))
        $bell.CloseFigure()
        $g.FillPath($white, $bell)
        $cr = $bs * 0.13
        $g.FillEllipse($white, [single]($bcx - $cr), [single]($bcy + $bs * 0.32), [single](2 * $cr), [single](2 * $cr))
    }
    $g.Dispose()
    return $bmp
}

$sizes = 16, 20, 24, 32, 40, 48, 64, 256
$pngs = foreach ($sz in $sizes) {
    $img = New-IconImage $sz
    $ms = New-Object IO.MemoryStream
    $img.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    if ($sz -eq 256) { $img.Save((Join-Path $OutDir 'Car-Reminders.png'), [Drawing.Imaging.ImageFormat]::Png) }
    $img.Dispose()
    , $ms.ToArray()
}
# An .ico with a PNG for every size (Windows Vista and later read these).
$out = New-Object IO.MemoryStream
$bw = New-Object IO.BinaryWriter $out
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $sz = $sizes[$i]; $len = $pngs[$i].Length
    $bw.Write([byte]($sz % 256)); $bw.Write([byte]($sz % 256)); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]$len); $bw.Write([uint32]$offset)
    $offset += $len
}
foreach ($pn in $pngs) { $bw.Write($pn) }
$bw.Flush()
[IO.File]::WriteAllBytes((Join-Path $OutDir 'Car-Reminders.ico'), $out.ToArray())
Write-Output "Car-Reminders.ico ($($sizes -join ', ') px) and Car-Reminders.png in $OutDir, colour $Colour"

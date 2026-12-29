# Copyright (c) 2026 BaoNMT. SPDX-License-Identifier: GPL-3.0-or-later
# Draw an original ISO document/disc icon (no third-party artwork).
param([string]$Output = (Join-Path $PSScriptRoot '..\src\app\assets\LocalISOBoot.ico'))
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$frames = @()
foreach ($size in @(16,24,32,48,64,128,256)) {
    $bitmap = New-Object Drawing.Bitmap($size,$size,[Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bitmap)
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $g.ScaleTransform($size/256.0,$size/256.0)
    $g.Clear([Drawing.Color]::Transparent)
    $navy = [Drawing.Color]::FromArgb(21,43,65)
    $paper = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(232,242,248))
    $edge = New-Object Drawing.Pen($navy,8)
    $path = New-Object Drawing.Drawing2D.GraphicsPath
    $path.AddPolygon([Drawing.PointF[]]@((New-Object Drawing.PointF(37,14)),(New-Object Drawing.PointF(158,14)),(New-Object Drawing.PointF(221,77)),(New-Object Drawing.PointF(221,238)),(New-Object Drawing.PointF(37,238))))
    $g.FillPath($paper,$path); $g.DrawPath($edge,$path)
    $fold = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(134,174,198))
    $g.FillPolygon($fold,[Drawing.PointF[]]@((New-Object Drawing.PointF(158,14)),(New-Object Drawing.PointF(158,77)),(New-Object Drawing.PointF(221,77))))
    $g.DrawLines($edge,[Drawing.PointF[]]@((New-Object Drawing.PointF(158,14)),(New-Object Drawing.PointF(158,77)),(New-Object Drawing.PointF(221,77))))
    $discRect=New-Object Drawing.Rectangle(60,65,142,142)
    $disc=New-Object Drawing.Drawing2D.LinearGradientBrush($discRect,[Drawing.Color]::FromArgb(92,202,210),[Drawing.Color]::FromArgb(44,102,177),45.0)
    $g.FillEllipse($disc,$discRect); $g.DrawEllipse($edge,$discRect)
    $shine=New-Object Drawing.Pen([Drawing.Color]::FromArgb(190,240,242),9)
    $g.DrawArc($shine,72,77,118,118,205,80)
    $g.FillEllipse($paper,111,116,40,40); $g.DrawEllipse($edge,111,116,40,40)
    $label=New-Object Drawing.SolidBrush($navy)
    $g.FillRectangle($label,53,185,152,44)
    $font=New-Object Drawing.Font('Segoe UI',31,[Drawing.FontStyle]::Bold,[Drawing.GraphicsUnit]::Pixel)
    $fmt=New-Object Drawing.StringFormat; $fmt.Alignment='Center'; $fmt.LineAlignment='Center'
    $g.DrawString('ISO',$font,[Drawing.Brushes]::White,(New-Object Drawing.RectangleF(53,185,152,44)),$fmt)
    $stream=New-Object IO.MemoryStream
    $bitmap.Save($stream,[Drawing.Imaging.ImageFormat]::Png)
    $frames+=@(@{Size=$size;Data=$stream.ToArray()})
    foreach($obj in @($stream,$fmt,$font,$label,$shine,$disc,$fold,$path,$edge,$paper,$g,$bitmap)){$obj.Dispose()}
}
$file=[IO.File]::Create([IO.Path]::GetFullPath($Output)); $writer=New-Object IO.BinaryWriter($file)
try {
    $writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]$frames.Count)
    $offset=6+16*$frames.Count
    foreach($frame in $frames){
        $dim=[byte]($frame.Size % 256)
        $writer.Write($dim);$writer.Write($dim);$writer.Write([byte]0);$writer.Write([byte]0)
        $writer.Write([uint16]1);$writer.Write([uint16]32);$writer.Write([uint32]$frame.Data.Length);$writer.Write([uint32]$offset)
        $offset+=$frame.Data.Length
    }
    foreach($frame in $frames){$writer.Write([byte[]]$frame.Data)}
} finally {$writer.Dispose()}

param(
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
# فقط تبدیل قالب و اندازهٔ آیکون موجود؛ طرح اصلی دست‌نخورده می‌ماند.
$taskSource = Join-Path $ProjectRoot 'software\tablet-android\app\src\main\res\drawable-nodpi\homa_launcher.png'
$taskTarget = Join-Path $ProjectRoot 'software\windows\windows\runner\resources\homa.ico'
$taskImage = [System.Drawing.Image]::FromFile($taskSource)
$taskFrames = @()
try {
    foreach ($taskSize in @(16, 24, 32, 48, 64, 128, 256)) {
        $taskBitmap = New-Object System.Drawing.Bitmap($taskSize, $taskSize)
        $taskGraphics = [System.Drawing.Graphics]::FromImage($taskBitmap)
        $taskMemory = New-Object System.IO.MemoryStream
        try {
            $taskGraphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $taskGraphics.DrawImage($taskImage, 0, 0, $taskSize, $taskSize)
            $taskBitmap.Save($taskMemory, [System.Drawing.Imaging.ImageFormat]::Png)
            $taskFrames += [pscustomobject]@{Size=$taskSize; Bytes=$taskMemory.ToArray()}
        } finally {
            $taskGraphics.Dispose()
            $taskBitmap.Dispose()
            $taskMemory.Dispose()
        }
    }
} finally { $taskImage.Dispose() }
$taskOutput = [System.IO.File]::Create($taskTarget)
$taskWriter = New-Object System.IO.BinaryWriter($taskOutput)
try {
    $taskWriter.Write([uint16]0)
    $taskWriter.Write([uint16]1)
    $taskWriter.Write([uint16]$taskFrames.Count)
    $taskOffset = 6 + 16 * $taskFrames.Count
    foreach ($taskFrame in $taskFrames) {
        $taskDimension = [byte]($taskFrame.Size % 256)
        $taskWriter.Write($taskDimension)
        $taskWriter.Write($taskDimension)
        $taskWriter.Write([byte]0)
        $taskWriter.Write([byte]0)
        $taskWriter.Write([uint16]1)
        $taskWriter.Write([uint16]32)
        $taskWriter.Write([uint32]$taskFrame.Bytes.Length)
        $taskWriter.Write([uint32]$taskOffset)
        $taskOffset += $taskFrame.Bytes.Length
    }
    foreach ($taskFrame in $taskFrames) { $taskWriter.Write([byte[]]$taskFrame.Bytes) }
} finally { $taskWriter.Dispose() }
Write-Output "Homa icon created: $taskTarget ($($taskFrames.Count) sizes)"

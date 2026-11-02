# پیوند پوشه‌های افزونهٔ Flutter فقط داخل خروجی ساخت؛ بدون تغییر Developer Mode ویندوز.
$workspace = 'F:\Homa'
foreach ($project in @('software\phone-flutter','software\windows')) {
    $projectRoot = Join-Path $workspace $project
    $metadata = Get-Content -LiteralPath (Join-Path $projectRoot '.flutter-plugins-dependencies') -Raw | ConvertFrom-Json
    foreach ($platformName in @('windows','linux')) {
        if (-not (Test-Path -LiteralPath (Join-Path $projectRoot $platformName))) { continue }
        $destination = Join-Path $projectRoot "$platformName\flutter\ephemeral\.plugin_symlinks"
        New-Item -ItemType Directory -Force -Path $destination | Out-Null
        foreach ($plugin in $metadata.plugins.$platformName) {
            $linkPath = Join-Path $destination $plugin.name
            if (-not (Test-Path -LiteralPath $linkPath)) {
                New-Item -ItemType Junction -Path $linkPath -Target $plugin.path | Out-Null
            }
        }
    }
}
Write-Output 'Flutter plugin directory links prepared.'

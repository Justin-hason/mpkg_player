<#
.SYNOPSIS
    用目录联接（junction）代替符号链接，解决没有开启 Windows「开发者模式」时
    Flutter 报 "Building with plugins requires symlink support" 的问题。

.DESCRIPTION
    Flutter 在 windows/flutter/ephemeral/.plugin_symlinks/<plugin> 建符号链接指向插件源码，
    创建符号链接需要开发者模式（或管理员）。junction（mklink /J）不需要任何特权，
    而 Dart 的 FileSystemEntity.typeSync(followLinks:false) 会把 junction 也识别成 link，
    因此 build 阶段的 symlink 检查会直接跳过。

    用法：先 flutter pub get，再跑本脚本，最后 flutter build windows --no-pub。
    （flutter pub get 自身会用 force:true 重建目录，必须在它之后再执行本脚本。）

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\link_plugins_junction.ps1
#>
[CmdletBinding()]
param(
    [string]$ProjectRoot = ''
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = Split-Path -Parent $PSScriptRoot
}
$depsFile = Join-Path $ProjectRoot '.flutter-plugins-dependencies'
if (-not (Test-Path $depsFile)) {
    throw "缺少 $depsFile，先运行 flutter pub get"
}

$json = Get-Content $depsFile -Raw | ConvertFrom-Json
$linkRoot = Join-Path $ProjectRoot 'windows\flutter\ephemeral\.plugin_symlinks'
New-Item -ItemType Directory -Force -Path $linkRoot | Out-Null

$plugins = @()
if ($json.plugins.windows) { $plugins = $json.plugins.windows }
if (-not $plugins -or $plugins.Count -eq 0) {
    Write-Host '没有 Windows 插件，无需处理。' -ForegroundColor Yellow
    return
}

foreach ($plugin in $plugins) {
    $name = $plugin.name
    $path = $plugin.path
    $link = Join-Path $linkRoot $name
    if (Test-Path -LiteralPath $link) {
        cmd /c rmdir "$link" 2>$null | Out-Null
    }
    $result = cmd /c mklink /J "$link" "$path" 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  junction $name -> $path" -ForegroundColor DarkGray
    } else {
        Write-Host "  失败 $name : $result" -ForegroundColor Red
    }
}
Write-Host "已建立 $($plugins.Count) 个插件 junction：$linkRoot" -ForegroundColor Green

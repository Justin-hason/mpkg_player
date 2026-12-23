<#
.SYNOPSIS
    在当前用户下注册/注销 .mpkg 文件关联，实现「双击 .mpkg 用 mpkg Unpacker 打开」。

.DESCRIPTION
    只写 HKCU（不需要管理员权限、不改系统级 ProgID）。
    注册后 Explorer 里双击 .mpkg 会用 mpkg Unpacker 打开；程序启动后自动进入解包面板（不会自动解包）。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\associate_mpkg.ps1
    powershell -ExecutionPolicy Bypass -File scripts\associate_mpkg.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [string]$ExePath = "",
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
$progId = 'mpkgUnpacker.mpkg'
$extKey = 'HKCU:\Software\Classes\.mpkg'
$progKey = "HKCU:\Software\Classes\$progId"

if ($Uninstall) {
    Remove-Item -Path $extKey -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path $progKey -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "已移除 .mpkg 文件关联。" -ForegroundColor Yellow
    return
}

if ([string]::IsNullOrWhiteSpace($ExePath)) {
    $candidates = @(
        (Join-Path $PSScriptRoot '..\build\windows\x64\runner\Release\mpkg_unpacker.exe'),
        (Join-Path $PSScriptRoot '..\build\windows\x64\runner\Profile\mpkg_unpacker.exe')
    ) | ForEach-Object { (Resolve-Path -ErrorAction SilentlyContinue $_) }
    if (-not $candidates) {
        throw "找不到构建产物，先运行 flutter build windows，或用 -ExePath 指定 mpkg_unpacker.exe。"
    }
    $ExePath = $candidates[0].Path
}

$ExePath = (Resolve-Path $ExePath).Path
New-Item -Path $extKey -Force | Out-Null
Set-ItemProperty -Path $extKey -Name '(default)' -Value $progId
New-Item -Path $progKey -Force | Out-Null
Set-ItemProperty -Path $progKey -Name '(default)' -Value 'mpkg 封包解包工具'
New-Item -Path "$progKey\DefaultIcon" -Force | Out-Null
Set-ItemProperty -Path "$progKey\DefaultIcon" -Name '(default)' -Value "`"$ExePath`",0"
New-Item -Path "$progKey\shell\open\command" -Force | Out-Null
Set-ItemProperty -Path "$progKey\shell\open\command" -Name '(default)' -Value "`"$ExePath`" `"%1`""

Write-Host "已关联 .mpkg -> $ExePath" -ForegroundColor Green
Write-Host "双击任意 .mpkg 即可用 mpkg Unpacker 打开；注销：-Uninstall" -ForegroundColor DarkGray

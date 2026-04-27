[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$envUrl = Read-Host "请输入你的 Dataverse 环境地址 (例如 https://org.crm.dynamics.com)"
if ([string]::IsNullOrWhiteSpace($envUrl)) {
    throw "环境地址不能为空。"
}

Write-Host "\n=== 第 1 步：登录 Power Platform ==="
Write-Host "如果浏览器弹出登录，请完成账号登录。"
pac auth create --url $envUrl

Write-Host "\n=== 第 2 步：构建并导出 Solution zip ==="
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$buildScript = Join-Path $scriptDir "build-clinical-portfolio-solution.ps1"

pwsh $buildScript -EnvironmentUrl $envUrl -SchemaPath "../config/clinical-portfolio-schema.json" -OutputZip "../dist/ClinicalPortfolio_unmanaged.zip"

Write-Host "\n=== 第 3 步：下一步（手动） ==="
Write-Host "打开 https://make.powerapps.com -> Solutions -> Import"
Write-Host "选择文件: powerapps/dist/ClinicalPortfolio_unmanaged.zip"

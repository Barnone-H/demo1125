[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$EnvironmentUrl,

    [Parameter(Mandatory = $false)]
    [string]$SchemaPath = "./config/clinical-portfolio-schema.json",

    [Parameter(Mandatory = $false)]
    [string]$OutputZip = "./dist/ClinicalPortfolio_unmanaged.zip"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$realScript = Join-Path $scriptDir "deploy/build-clinical-portfolio-solution.ps1"

if (-not (Test-Path $realScript)) {
    throw "Cannot find: $realScript"
}

pwsh $realScript -EnvironmentUrl $EnvironmentUrl -SchemaPath $SchemaPath -OutputZip $OutputZip

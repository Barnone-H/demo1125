[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$realScript = Join-Path $scriptDir "deploy/quick-start.ps1"

if (-not (Test-Path $realScript)) {
    throw "Cannot find: $realScript"
}

pwsh $realScript

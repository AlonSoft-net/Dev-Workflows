#!/usr/bin/env pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
Builds the engine's solution and runs its tests, as the check map's Engine check.

.DESCRIPTION
Builds AlonSoft.DevWorkflows.slnx in its Release configuration, with the .NET SDK its global.json pins, and runs every
test assembly on Microsoft.Testing.Platform. The restore is locked, so a package lock file out of step with what the
projects ask for fails the build, naming it. It fails where the build or a test fails, naming the exit code.

.EXAMPLE
./engine/build.ps1
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The SDK and the test runner come from the engine's global.json, which dotnet reads from the folder it runs in.
Push-Location -LiteralPath $PSScriptRoot

try {
    & dotnet test --solution AlonSoft.DevWorkflows.slnx --configuration Release -p:RestoreLockedMode=true

    if ($LASTEXITCODE -ne 0) {
        throw "dotnet test failed on $(Join-Path $PSScriptRoot 'AlonSoft.DevWorkflows.slnx') with exit code $LASTEXITCODE."
    }
}
finally {
    Pop-Location
}

<#
.SYNOPSIS
  Forwards to `.ai\Scripts\Build_Windows_R2.ps1` so both entrypoints build the
  exact same Inno Setup single `.exe` + Cloudflare R2 `latest.json` package in
  `build\R2_Upload\app-updates\kallah-pos\windows\`.
#>
[CmdletBinding()]
param(
    [switch]$SkipFlutterBuild
)

$ErrorActionPreference = 'Stop'
$r2Script = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\.ai\Scripts\Build_Windows_R2.ps1'))
& $r2Script -SkipFlutterBuild:$SkipFlutterBuild

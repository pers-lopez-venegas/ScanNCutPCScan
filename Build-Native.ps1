# Derechos de autor © 2026 Personalizados López Venegas.
# SPDX-License-Identifier: GPL-2.0-only

$ErrorActionPreference = 'Stop'

$programFilesX86 = [Environment]::GetFolderPath('ProgramFilesX86')
$vswhere = Join-Path $programFilesX86 'Microsoft Visual Studio\Installer\vswhere.exe'
$visualStudio = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $visualStudio) {
    throw 'Install the MSVC x64 build tools for Visual Studio.'
}
$vcVersion = (Get-Content -LiteralPath (Join-Path $visualStudio 'VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt') -Raw).Trim()
$vc = Join-Path $visualStudio "VC\Tools\MSVC\$vcVersion"
$sdk = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -Name KitsRoot10).KitsRoot10
$sdkVersion = Get-ChildItem -LiteralPath (Join-Path $sdk 'Lib') -Directory |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'um\x64\winusb.lib') } |
    Sort-Object { [version] $_.Name } -Descending |
    Select-Object -First 1
if (-not $sdkVersion) {
    throw 'Install a Windows SDK that includes the x64 libraries.'
}

$source = Join-Path $PSScriptRoot 'Native'
$objects = Join-Path $PSScriptRoot 'obj\x64\Native'
$output = Join-Path $PSScriptRoot 'bin\x64\Native'
New-Item -ItemType Directory -Force -Path $objects, $output | Out-Null
$ml64 = Join-Path $vc 'bin\Hostx64\x64\ml64.exe'
$link = Join-Path $vc 'bin\Hostx64\x64\link.exe'

$modules = @('Program', 'Common', 'PcScanUsb', 'Files')
$objectFiles = @(
    foreach ($module in $modules) {
        $objectFile = Join-Path $objects "$module.obj"
        & $ml64 /nologo /c /W3 "/I$source" "/Fo$objectFile" (Join-Path $source "$module.asm") | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "MASM failed to assemble $module.asm." }
        $objectFile
    }
)

$executable = Join-Path $output 'ScanNCutPCScan.exe'
$libraryPaths = @(
    "/LIBPATH:$vc\lib\x64"
    "/LIBPATH:$($sdkVersion.FullName)\ucrt\x64"
    "/LIBPATH:$($sdkVersion.FullName)\um\x64"
)
$libraries = @('libcmt.lib', 'libvcruntime.lib', 'libucrt.lib', 'legacy_stdio_definitions.lib', 'kernel32.lib',
    'setupapi.lib', 'winusb.lib', 'gdiplus.lib', 'ole32.lib', 'shell32.lib')
& $link /nologo /machine:x64 /subsystem:console /dynamicbase /highentropyva /nxcompat "/out:$executable" @libraryPaths @objectFiles @libraries
if ($LASTEXITCODE -ne 0) { throw 'The native linker failed.' }
$executable

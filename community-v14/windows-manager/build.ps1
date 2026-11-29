param(
    [string]$OutputDirectory = (Join-Path $PSScriptRoot '../build/windows-manager'),
    [string]$FelToolsDirectory = (Join-Path $PSScriptRoot '../build/windows-fel'),
    [string]$PreviewToolsDirectory = (Join-Path $PSScriptRoot '../build/windows-preview')
)

$ErrorActionPreference = 'Stop'
$out = [IO.Path]::GetFullPath($OutputDirectory)
New-Item -Path $out -ItemType Directory -Force | Out-Null
$compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
if (-not (Test-Path -LiteralPath $compiler)) {
    $compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework/v4.0.30319/csc.exe'
}
$application = Join-Path $out 'CHA Game List Manager.exe'
$sources = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.cs' -File | ForEach-Object FullName)
$launcher = Join-Path $PSScriptRoot 'assets/usb_exec.sh'
$diagrams = Join-Path $PSScriptRoot '../src/choko/cha-control-diagrams.txt'
$felFiles = 'sunxi-fel.exe', 'libusb-1.0.dll' | ForEach-Object { Join-Path $FelToolsDirectory $_ }
if ($felFiles | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) }) {
    throw 'Build the portable FEL tools with bridge/build-fel.ps1 or point -FelToolsDirectory at the prepared tools.'
}
$manifest = [IO.Path]::GetTempFileName()
try {
    $felFiles | ForEach-Object { (Get-FileHash -LiteralPath $_).Hash.ToLowerInvariant() } |
        Set-Content -LiteralPath $manifest -Encoding ascii
    $arguments = @('/nologo', '/target:winexe', '/optimize+', '/langversion:5', '/codepage:65001',
        '/r:System.Core.dll', '/r:System.Drawing.dll', '/r:System.Windows.Forms.dll', '/r:System.IO.Compression.dll',
        "/out:$application", "/resource:$launcher,usb_exec.sh", "/resource:$manifest,fel-checksums", "/resource:$diagrams,control-diagrams")
    & $compiler @arguments @sources
    if ($LASTEXITCODE -ne 0) { throw 'The Windows application failed to compile.' }
} finally { Remove-Item -LiteralPath $manifest }
$documents = 'README.md', 'AUTOMATIC-LISTS-LICENSE', 'bridge/FEL-NOTICES.md' | ForEach-Object { Join-Path $PSScriptRoot $_ }
Copy-Item -LiteralPath $documents -Destination $out
$bridge = Join-Path $out 'bridge'
New-Item -Path $bridge -ItemType Directory -Force | Out-Null
$scripts = 'standalone.sh', 'core-maintenance.sh', 'mailbox.sh', 'report.img.gz' | ForEach-Object { Join-Path $PSScriptRoot "bridge/$_" }
Copy-Item -LiteralPath $scripts -Destination $bridge
Copy-Item -LiteralPath $felFiles -Destination $bridge
Copy-Item -LiteralPath "$PreviewToolsDirectory/ogg-preview.exe" -Destination $bridge
Copy-Item -LiteralPath "$PreviewToolsDirectory/STB-LICENSE" -Destination $out
Write-Output $application

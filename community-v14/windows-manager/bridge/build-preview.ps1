param(
    [Parameter(Mandatory)][string]$SourceDirectory,
    [Parameter(Mandatory)][string]$CompilerDirectory,
    [string]$OutputDirectory = (Join-Path $PSScriptRoot '../../build/windows-preview')
)

$ErrorActionPreference = 'Stop'
$source = (Resolve-Path -LiteralPath $SourceDirectory).Path
$compiler = (Resolve-Path -LiteralPath $CompilerDirectory).Path
$out = [IO.Path]::GetFullPath($OutputDirectory)
$files = @{
    'stb_vorbis.c' = '97a8febc738e6a29fafc8d8bc557c7f17ad3db7ba6544485f59395cc6008b764'
    'STB-LICENSE' = 'eb36e45c704dd0b59730115523e089b051852625b4db0a6fe76c991900af20e7'
}
foreach ($entry in $files.GetEnumerator()) {
    if ((Get-FileHash -LiteralPath (Join-Path $source $entry.Key)).Hash -ne $entry.Value) {
        throw "Preview source does not match the pinned revision: $($entry.Key)"
    }
}
New-Item -Path $out -ItemType Directory -Force | Out-Null
$flags = @('-std=gnu99','-Os','-s','-static','-municode',"-I$source",'-o',"$out/ogg-preview.exe")
& "$compiler/i686-w64-mingw32-gcc.exe" @flags "$PSScriptRoot/ogg-preview.c"
if ($LASTEXITCODE -ne 0) { throw 'Could not build the music preview decoder.' }
Copy-Item -LiteralPath "$source/STB-LICENSE" -Destination $out

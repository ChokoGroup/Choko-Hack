param(
    [Parameter(Mandatory)][string]$SourceDirectory,
    [Parameter(Mandatory)][string]$CompilerDirectory,
    [string]$OutputDirectory = (Join-Path $PSScriptRoot '../../build/windows-fel')
)

$ErrorActionPreference = 'Stop'
$sources = (Resolve-Path -LiteralPath $SourceDirectory).Path
$compiler = (Resolve-Path -LiteralPath $CompilerDirectory).Path
$output = [IO.Path]::GetFullPath($OutputDirectory)
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('cha-fel-' + [guid]::NewGuid().ToString('N'))
$archives = [ordered]@{
    'sunxi.tar.gz' = '3430c4e3602aca30e73dddb438a4b15907efad73518ce85d7dfb2a98e40b7dc6'
    'zlib.tar.gz'  = '17e88863f3600672ab49182f217281b6fc4d3c762bde361935e436a95214d05c'
    'dtc.tar.gz'   = '8f1486962f093f28a2f79f01c1fd82f144ef640ceabe555536d43362212ceb7c'
    'libusb.7z'    = '19835e290f46fab6bd8ce4be6ab7dc5209f1c04bad177065df485e51dc4118c8'
}
New-Item -Path $scratch,$output -ItemType Directory -Force | Out-Null
try {
    foreach ($entry in $archives.GetEnumerator()) {
        $archive = Join-Path $sources $entry.Key
        if ((Get-FileHash -LiteralPath $archive).Hash -ne $entry.Value) {
            throw "Archive does not match the pinned source: $($entry.Key)"
        }
        & tar.exe -xf $archive -C $scratch
        if ($LASTEXITCODE -ne 0) { throw "Could not extract $($entry.Key)" }
    }
    $sunxi = Join-Path $scratch 'sunxi-tools-34dfa20f8284273085666436e4cac09af19646c8'
    $zlib = Join-Path $scratch 'zlib-1.3.1'
    $fdt = Join-Path $scratch 'dtc-1.7.2/libfdt'
    $delta = Join-Path $PSScriptRoot 'sunxi-tools-warm.patch'
    Push-Location $sunxi
    try {
        & "$compiler/patch.exe" -p1 -i $delta
        if ($LASTEXITCODE -ne 0) { throw 'Could not apply the warm-FEL patch.' }
        '#define VERSION "34dfa20 (CHA warm FEL)"' | Set-Content -Encoding ascii version.h
        $core = @('fel.c','fit_image.c','progress.c','soc_info.c','fel_lib.c','fel-spiflash.c')
        $compression = 'adler32','compress','crc32','deflate','inffast','inflate','inftrees','trees','uncompr','zutil' |
            ForEach-Object { "$zlib/$_.c" }
        $tree = Get-ChildItem -LiteralPath $fdt -Filter '*.c' | ForEach-Object FullName
        $flags = @('-std=gnu99','-DNO_MMAP','-D_DEFAULT_SOURCE','-DWIN32_LEAN_AND_MEAN','-DZ_SOLO',
            '-Os','-static','-static-libgcc','-Iinclude',"-I$scratch/include","-I$zlib","-I$fdt",'-s',
            '-o',"$output/sunxi-fel.exe")
        $libs = @("$scratch/MinGW32/static/libusb-1.0.dll.a",'-lws2_32','-lwinpthread')
        & "$compiler/i686-w64-mingw32-gcc.exe" @flags @core @compression @tree @libs
        if ($LASTEXITCODE -ne 0) { throw 'The Windows FEL tool failed to compile.' }
    } finally { Pop-Location }
    Copy-Item -LiteralPath "$scratch/MinGW32/dll/libusb-1.0.dll" -Destination $output
} finally {
    $resolved = (Resolve-Path -LiteralPath $scratch).Path
    if ($resolved -eq $scratch -and (Split-Path -Leaf $resolved).StartsWith('cha-fel-')) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}

# Run from PowerShell with a Godot 4.8 console executable and Zig 0.14.1.
param([string]$Godot = "godot", [string]$Zig = "zig")

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$work = "$root/build/native_predict"
$bin = "$root/turn-based-test/bin"
$compiler = (Get-Command $Zig -CommandType Application).Source
$engine = (Get-Command $Godot -CommandType Application).Source
New-Item -ItemType Directory -Force -Path $work, $bin | Out-Null
Push-Location $work
try {
    & $engine --headless --log-file "$work/header.log" --dump-gdextension-interface
    if ($LASTEXITCODE) { throw "Godot header generation failed" }
    # Ship one optimized library for both editor and release. Avoid -march=native.
    & $compiler c++ -std=c++17 -target x86_64-windows-gnu -mcpu=baseline -O3 -ffp-contract=off -Wall -Wextra -shared -s -I . "$PSScriptRoot/predictor.cpp" "$PSScriptRoot/battle_grid.cpp" "$PSScriptRoot/encoder.cpp" "$PSScriptRoot/extension.cpp" -o neural_predictor.dll
    if ($LASTEXITCODE) { throw "Native predictor compilation failed" }
    Copy-Item -LiteralPath "$work/neural_predictor.dll" -Destination "$bin/neural_predictor.dll" -Force
} finally {
    Pop-Location
}

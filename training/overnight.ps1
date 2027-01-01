# Run from PowerShell. Defaults to eight hours of paired 3v3 matches.
param(
    [string]$Output = "build/overnight.db",
    [int]$Seconds = 28800,
    [switch]$Resume,
    [string]$Godot,
    [string]$Python
)
$ErrorActionPreference = 'Stop'
if (-not $Godot) {
    $Godot = (Get-Command godot -CommandType Application -ErrorAction SilentlyContinue).Source
    if (-not $Godot) {
        $Godot = "$HOME/Downloads/Godot_v4.8-stable_win64.exe/Godot_v4.8-stable_win64_console.exe"
    }
}
if (-not $Python) {
    $Python = (Get-Command python -CommandType Application -ErrorAction SilentlyContinue).Source
    if (-not $Python -or $Python -like '*WindowsApps*') {
        $Python = "$HOME/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/python.exe"
    }
}
if (-not (Get-Command $Godot -ErrorAction SilentlyContinue)) { throw "Specify -Godot with the Godot executable path." }
if (-not (Get-Command $Python -ErrorAction SilentlyContinue)) { throw "Specify -Python with a Python 3 executable path." }
$options = @($Output, '--godot', $Godot, '--seconds', $Seconds)
if ($Resume) { $options += '--resume' }
& $Python "$PSScriptRoot/generate.py" @options
if ($LASTEXITCODE -ne 0) { throw "Generator stopped. Check the message above before resuming." }

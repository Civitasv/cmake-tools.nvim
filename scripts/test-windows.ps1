# Native Windows test runner with a separate HOME/XDG state per test file.
param([Parameter(Mandatory=$true)][string[]]$Files)
$ErrorActionPreference = 'Stop'
$root = (Get-Location).Path
$failed = $false
$envNames = @('HOME', 'USERPROFILE', 'XDG_DATA_HOME', 'XDG_CACHE_HOME', 'XDG_STATE_HOME', 'XDG_CONFIG_HOME', 'TEMP', 'TMP', 'CMAKE_TOOLS_TEST_FILE')
foreach ($file in $Files) {
    $suite = Join-Path ([System.IO.Path]::GetTempPath()) ("cmake-tools-" + [Guid]::NewGuid().ToString("N"))
    $saved = @{}
    try {
        foreach ($name in $envNames) {
            $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        New-Item -ItemType Directory -Path $suite | Out-Null
        foreach ($name in @('home','data','cache','state','config','tmp')) {
            New-Item -ItemType Directory -Path (Join-Path $suite $name) | Out-Null
        }
        $env:HOME = Join-Path $suite 'home'
        $env:USERPROFILE = $env:HOME
        $env:XDG_DATA_HOME = Join-Path $suite 'data'
        $env:XDG_CACHE_HOME = Join-Path $suite 'cache'
        $env:XDG_STATE_HOME = Join-Path $suite 'state'
        $env:XDG_CONFIG_HOME = Join-Path $suite 'config'
        $env:TEMP = Join-Path $suite 'tmp'
        $env:TMP = $env:TEMP
        $env:CMAKE_TOOLS_TEST_FILE = (Resolve-Path $file).Path
        $output = & nvim --headless --noplugin -i NONE -u tests/minimal_init.vim -c 'lua require("plenary.busted").run(vim.env.CMAKE_TOOLS_TEST_FILE)' 2>&1
        $code = $LASTEXITCODE
        $output | ForEach-Object { Write-Host $_ }
        $plain = (($output | ForEach-Object { "$_" }) -join "`n") -replace '\x1b\[[0-9;]*m', ''
        if ($code -ne 0 -or $plain -notmatch '(?m)^Success\s*:\s*[1-9][0-9]*\s*$' -or $plain -notmatch '(?m)^Failed\s*:\s*0\s*$' -or $plain -notmatch '(?m)^Errors\s*:\s*0\s*$') {
            $failed = $true
        }
    } finally {
        foreach ($name in $envNames) {
            [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process')
        }
        Remove-Item -Recurse -Force $suite -ErrorAction SilentlyContinue
    }
}
if ($failed) { exit 1 }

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
        Write-Host "Running $file"
        $info = [System.Diagnostics.ProcessStartInfo]::new()
        $info.FileName = (Get-Command nvim -CommandType Application).Source
        $info.WorkingDirectory = $root
        $info.UseShellExecute = $false
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        foreach ($arg in @('--headless','--noplugin','-i','NONE','-u','tests/minimal_init.vim','-c','lua dofile(vim.g.cmake_tools_root .. "/tests/runner.lua").run(vim.env.CMAKE_TOOLS_TEST_FILE)')) {
            $info.ArgumentList.Add($arg)
        }
        $process = [System.Diagnostics.Process]::Start($info)
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(90000)) {
            Write-Host "Suite timed out: $file"
            $process.Kill($true)
            $process.WaitForExit()
            $failed = $true
        }
        $code = $process.ExitCode
        $drained = [System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($stdout,$stderr), 10000)
        if (-not $drained) {
            Write-Host "Output streams did not close: $file"
            $failed = $true
        }
        $output = ""
        if ($stdout.IsCompletedSuccessfully) { $output += $stdout.Result }
        if ($stderr.IsCompletedSuccessfully) { $output += "`n" + $stderr.Result }
        Write-Host $output
        $process.Dispose()
        $plain = $output -replace '\x1b\[[0-9;]*m', ''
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

param([Parameter(Mandatory)][string]$Executable)

$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path $Executable).Path
foreach ($scenario in 'plain', 'resource', 'removed-resource', 'request', 'custom-scheme') {
    $ready = Join-Path ([IO.Path]::GetTempPath()) ("webview-shutdown-" + [guid]::NewGuid())
    $start = [Diagnostics.ProcessStartInfo]::new($exe)
    $start.WorkingDirectory = Split-Path $exe
    $start.UseShellExecute = $false
    $start.EnvironmentVariables['WEBVIEW_ALL_SHUTDOWN_READY'] = $ready
    $start.EnvironmentVariables['WEBVIEW_ALL_SHUTDOWN_SCENARIO'] = $scenario
    $app = [Diagnostics.Process]::Start($start)
    try {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while (!$app.HasExited -and $timer.Elapsed.TotalSeconds -lt 60) {
            $app.Refresh()
            if ((Test-Path -LiteralPath $ready) -and $app.MainWindowTitle -eq 'platform_example') {
                break
            }
            Start-Sleep -Milliseconds 100
        }
        if (Test-Path -LiteralPath "$ready.error") {
            throw (Get-Content -LiteralPath "$ready.error" -Raw)
        }
        if ($app.HasExited) {
            throw "The example exited before the window was closed (exit code $($app.ExitCode))."
        }
        if (!(Test-Path -LiteralPath $ready) -or $app.MainWindowTitle -ne 'platform_example') {
            throw 'The example did not show its window with a loaded WebView.'
        }
        if (!$app.CloseMainWindow() -or !$app.WaitForExit(30000)) {
            throw 'The example did not exit after closing its window.'
        }
        if ($app.ExitCode -ne 0) {
            throw "Closing the window with a live WebView returned $($app.ExitCode)."
        }
        Write-Output "Passed Windows WebView shutdown ($scenario)."
    } catch {
        throw "Windows WebView shutdown ($scenario) failed. $($_.Exception.Message)"
    } finally {
        if (!$app.HasExited) {
            $app.Kill()
            $null = $app.WaitForExit(5000)
        }
        $app.Dispose()
        Remove-Item -LiteralPath $ready, "$ready.error" -Force -ErrorAction SilentlyContinue
    }
}

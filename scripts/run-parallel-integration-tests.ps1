[CmdletBinding()]
param(
    [string[]]$MinecraftVersions = @("1.21.7", "1.21.8"),
    [string[]]$Fixtures = @("apple_reward", "death_penalty", "minimum_health_floor", "player_isolation"),
    [string]$JavaHeap = "1G",
    [int]$MaxParallel = 2,
    [int]$TimeoutSeconds = 240
)

$ErrorActionPreference = "Stop"
if ($MaxParallel -lt 1) {
    throw "MaxParallel must be at least 1."
}

$RootDir = Split-Path -Parent $PSScriptRoot
$RunId = Get-Date -Format "yyyyMMdd-HHmmss"
$OutputRoot = Join-Path $RootDir "parallel-test-results-$RunId"
New-Item -ItemType Directory -Force -Path $OutputRoot | Out-Null
$RunnerScript = Join-Path $PSScriptRoot "run-integration-tests.ps1"

$pending = [System.Collections.Queue]::new()
foreach ($minecraftVersion in $MinecraftVersions) {
    foreach ($fixture in $Fixtures) {
        $pending.Enqueue([PSCustomObject]@{
            Id = "$minecraftVersion-$fixture"
            MinecraftVersion = $minecraftVersion
            Fixture = $fixture
        })
    }
}

$active = @()
$completed = @()
$stopwatch = [Diagnostics.Stopwatch]::StartNew()

function Start-TestJob {
    param([object]$WorkItem)

    $serverDirectory = "ci-server-parallel-$($WorkItem.Id)"
    $stdoutPath = Join-Path $OutputRoot "$($WorkItem.Id).stdout.log"
    $stderrPath = Join-Path $OutputRoot "$($WorkItem.Id).stderr.log"
    $argumentList = @(
        "-NoProfile"
        "-ExecutionPolicy", "Bypass"
        "-File", ('"' + $RunnerScript + '"')
        "-MinecraftVersion", $WorkItem.MinecraftVersion
        "-TestName", $WorkItem.Fixture
        "-ServerDirectory", $serverDirectory
        "-JavaHeap", $JavaHeap
    )

    $process = Start-Process powershell.exe -ArgumentList $argumentList -WorkingDirectory $RootDir -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath -PassThru
    return [PSCustomObject]@{
        Id = $WorkItem.Id
        Process = $process
        Started = Get-Date
        Stdout = $stdoutPath
        Stderr = $stderrPath
    }
}

while ($pending.Count -gt 0 -or $active.Count -gt 0) {
    while ($active.Count -lt $MaxParallel -and $pending.Count -gt 0) {
        $job = Start-TestJob -WorkItem $pending.Dequeue()
        $active += $job
        Write-Output "Started $($job.Id) (PID $($job.Process.Id)); active=$($active.Count)/$MaxParallel"
    }

    foreach ($job in @($active)) {
        if ($job.Process.HasExited) {
            $job.Process.Refresh()
            $completed += $job
        }
    }
    $active = @($active | Where-Object { -not $_.Process.HasExited })

    if ($stopwatch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
        foreach ($job in $active) {
            Stop-Process -Id $job.Process.Id -Force -ErrorAction SilentlyContinue
        }
        throw "Parallel integration run exceeded $TimeoutSeconds seconds. Results are in $OutputRoot"
    }
    if ($active.Count -gt 0) {
        Start-Sleep -Seconds 1
    }
}

$stopwatch.Stop()
$failed = @()
Write-Output ""
Write-Output "Parallel integration results:"
foreach ($job in $completed) {
    $job.Process.Refresh()
    $duration = ((Get-Date) - $job.Started).TotalSeconds
    $status = if ($job.Process.ExitCode -eq 0) { "PASS" } else { "FAIL ($($job.Process.ExitCode))" }
    Write-Output ("{0}: {1}, {2:N1}s" -f $job.Id, $status, $duration)
    if ($job.Process.ExitCode -ne 0) {
        $failed += $job
    }
}

Write-Output ("Total wall-clock time: {0:N1}s" -f $stopwatch.Elapsed.TotalSeconds)
Write-Output "Logs: $OutputRoot"

if ($failed.Count -gt 0) {
    exit 1
}

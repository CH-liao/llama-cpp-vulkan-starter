<#
.SYNOPSIS
    Monitors real-time memory usage and Windows GPU Compute utilization for llama-server.
.DESCRIPTION
    Reads Windows Performance Counters to inspect llama-server system RAM,
    shared/dedicated GPU memory allocation, and per-engine GPU utilization percentages.
.EXAMPLE
    .\monitor_gpu.ps1
    .\monitor_gpu.ps1 -Samples 10 -IntervalSec 1
#>

param(
    [int]$Samples = 5,
    [int]$IntervalSec = 1
)

# 1. Check whether llama-server is currently running
$proc = Get-Process -Name "llama-server" -ErrorAction SilentlyContinue
if (-not $proc) {
    Write-Host "[Info] No running llama-server process detected." -ForegroundColor Yellow
    Write-Host "Start the server with .\start_server.ps1 first, then run this monitor again." -ForegroundColor Yellow
    exit 0
}

Write-Host "=== llama-server Process Status ===" -ForegroundColor Cyan
$proc | Select-Object Id, ProcessName,
    @{ N = "RAM_GB"; E = { [math]::Round($_.WorkingSet64 / 1GB, 2) } },
    @{ N = "CPU_Sec"; E = { [math]::Round($_.CPU, 2) } } | Format-Table -AutoSize

# Build PID prefix list to tag all matching llama-server instances
$pidPrefixes = @($proc | ForEach-Object { "pid_$($_.Id)_" })

# 2. Query GPU shared and dedicated memory consumed by llama-server
Write-Host "=== llama-server GPU Memory Usage ===" -ForegroundColor Cyan
$memCounters = (Get-Counter '\GPU Process Memory(*)\Shared Usage', '\GPU Process Memory(*)\Dedicated Usage' -ErrorAction SilentlyContinue).CounterSamples
foreach ($sample in $memCounters) {
    $matched = $false
    foreach ($prefix in $pidPrefixes) {
        if ($sample.InstanceName -like "$prefix*") {
            $matched = $true
            break
        }
    }
    if ($matched -and $sample.CookedValue -gt 0) {
        $metricName = ($sample.Path -split '\\')[-1]
        $mb = [math]::Round($sample.CookedValue / 1MB, 1)
        Write-Host ("{0} | {1}: {2} MB" -f $sample.InstanceName, $metricName, $mb)
    }
}

# 3. Sample live GPU engine utilization (Vulkan LLM workloads primarily use engtype_compute)
Write-Host ""
Write-Host "=== Live GPU Engine Utilization ($Samples samples, ${IntervalSec}s interval) ===" -ForegroundColor Green
$gpuSamples = Get-Counter '\GPU Engine(*)\Utilization Percentage' -SampleInterval $IntervalSec -MaxSamples $Samples -ErrorAction SilentlyContinue

$tick = 0
foreach ($snap in $gpuSamples) {
    $tick++
    Write-Host ("--- Sample {0} ({1}) ---" -f $tick, $snap.Timestamp.ToString("HH:mm:ss")) -ForegroundColor Yellow
    $active = $snap.CounterSamples |
        Where-Object { $_.CookedValue -gt 0.5 } |
        Sort-Object CookedValue -Descending |
        Select-Object -First 8

    if (-not $active) {
        Write-Host "  (No active high-utilization GPU engines detected)" -ForegroundColor DarkGray
        continue
    }

    foreach ($item in $active) {
        $isLlama = $false
        foreach ($prefix in $pidPrefixes) {
            if ($item.InstanceName -like "$prefix*") {
                $isLlama = $true
                break
            }
        }
        $tag = if ($isLlama) { "[llama-server] " } else { "               " }
        $pct = [math]::Round($item.CookedValue, 1)
        Write-Host ("{0}{1}: {2}%" -f $tag, $item.InstanceName, $pct)
    }
}

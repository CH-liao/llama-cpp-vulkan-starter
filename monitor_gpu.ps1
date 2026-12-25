<#
.SYNOPSIS
    Monitors real-time memory usage and Windows GPU Compute utilization for llama-server.
.DESCRIPTION
    Uses locale-independent Windows CIM performance classes
    (Win32_PerfFormattedData_GPUPerformanceCounters_*) so it works reliably across
    English, Chinese, Japanese, and other localized Windows 10/11 installations.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\monitor_gpu.ps1
    powershell -ExecutionPolicy Bypass -File .\monitor_gpu.ps1 -Samples 10 -IntervalSec 1
#>

param(
    [ValidateRange(1, 3600)]
    [int]$Samples = 5,

    [ValidateRange(1, 60)]
    [int]$IntervalSec = 1
)

# 1. Check whether llama-server is currently running
$proc = Get-Process -Name "llama-server" -ErrorAction SilentlyContinue
if (-not $proc) {
    Write-Host "[Info] No running llama-server process detected." -ForegroundColor Yellow
    Write-Host "Start the server with .\ai or start_server.ps1 first, then run this monitor again." -ForegroundColor Yellow
    exit 0
}

Write-Host "=== llama-server Process Status ===" -ForegroundColor Cyan
$proc | Select-Object Id, ProcessName,
    @{ N = "RAM_GB"; E = { [math]::Round($_.WorkingSet64 / 1GB, 2) } },
    @{ N = "CPU_Sec"; E = { if ($null -ne $_.CPU) { [math]::Round($_.CPU, 2) } else { "N/A" } } } | Format-Table -AutoSize

# Build PID prefix list to match all active llama-server instances
$pidPrefixes = @($proc | ForEach-Object { "pid_$($_.Id)_" })

function Test-LlamaInstanceName {
    param([string]$InstanceName)
    foreach ($prefix in $pidPrefixes) {
        if ($InstanceName -like "$prefix*") {
            return $true
        }
    }
    return $false
}

# 2. Query locale-independent GPU memory usage via CIM
Write-Host "=== llama-server GPU Memory Usage ===" -ForegroundColor Cyan
$gpuMem = Get-CimInstance -ClassName Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory -ErrorAction SilentlyContinue
if (-not $gpuMem) {
    Write-Host "[Notice] Windows GPU Process Memory counters are unavailable on this system." -ForegroundColor DarkGray
} else {
    $matchedAny = $false
    foreach ($entry in $gpuMem) {
        if (Test-LlamaInstanceName -InstanceName $entry.Name) {
            $sharedMB = [math]::Round($entry.SharedUsage / 1MB, 1)
            $dedicatedMB = [math]::Round($entry.DedicatedUsage / 1MB, 1)
            if ($sharedMB -gt 0 -or $dedicatedMB -gt 0) {
                $matchedAny = $true
                Write-Host ("{0} | Shared: {1} MB | Dedicated: {2} MB" -f $entry.Name, $sharedMB, $dedicatedMB)
            }
        }
    }
    if (-not $matchedAny) {
        Write-Host "  (No GPU memory allocation reported for llama-server yet)" -ForegroundColor DarkGray
    }
}

# 3. Sample locale-independent live GPU engine utilization via CIM
Write-Host ""
Write-Host "=== Live GPU Engine Utilization ($Samples samples, ${IntervalSec}s interval) ===" -ForegroundColor Green

for ($tick = 1; $tick -le $Samples; $tick++) {
    $timestamp = (Get-Date).ToString("HH:mm:ss")
    Write-Host ("--- Sample {0}/{1} ({2}) ---" -f $tick, $Samples, $timestamp) -ForegroundColor Yellow

    $engines = Get-CimInstance -ClassName Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction SilentlyContinue
    if (-not $engines) {
        Write-Host "  [Notice] Windows GPU Engine counters are unavailable on this system." -ForegroundColor DarkGray
        break
    }

    $active = $engines |
        Where-Object { $_.UtilizationPercentage -gt 0 } |
        Sort-Object UtilizationPercentage -Descending |
        Select-Object -First 8

    if (-not $active) {
        Write-Host "  (No active GPU engine load above 0%)" -ForegroundColor DarkGray
    } else {
        foreach ($item in $active) {
            $tag = if (Test-LlamaInstanceName -InstanceName $item.Name) { "[llama-server] " } else { "               " }
            Write-Host ("{0}{1}: {2}%" -f $tag, $item.Name, $item.UtilizationPercentage)
        }
    }

    if ($tick -lt $Samples) {
        Start-Sleep -Seconds $IntervalSec
    }
}

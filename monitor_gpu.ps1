<#
.SYNOPSIS
    即時監測 llama-server 的記憶體佔用與 Windows GPU Compute 引擎使用率
.DESCRIPTION
    透過 Windows 效能計數器 (Performance Counters) 讀取 llama-server 行程所消耗的
    系統記憶體、共享 GPU 記憶體 (Shared Usage) 與各 GPU 引擎即時負載。
.EXAMPLE
    .\monitor_gpu.ps1
    .\monitor_gpu.ps1 -Samples 10 -IntervalSec 1
#>

param(
    [int]$Samples = 5,
    [int]$IntervalSec = 1
)

# 1. 檢查 llama-server 行程是否存在
$proc = Get-Process -Name "llama-server" -ErrorAction SilentlyContinue
if (-not $proc) {
    Write-Host "[提示] 目前沒有偵測到執行中的 llama-server 行程。" -ForegroundColor Yellow
    Write-Host "請先執行 .\start_server.ps1 啟動模型後再進行監測。" -ForegroundColor Yellow
    exit 0
}

Write-Host "=== llama-server 行程狀態 ===" -ForegroundColor Cyan
$proc | Select-Object Id, ProcessName,
    @{ N = "RAM_GB"; E = { [math]::Round($_.WorkingSet64 / 1GB, 2) } },
    @{ N = "CPU_Sec"; E = { [math]::Round($_.CPU, 2) } } | Format-Table -AutoSize

# 建立每個 PID 的前綴清單，支援多個執行個體辨識
$pidPrefixes = @($proc | ForEach-Object { "pid_$($_.Id)_" })

# 2. 讀取 llama-server 的 GPU 共享／專用記憶體使用量
Write-Host "=== llama-server GPU 記憶體佔用 ===" -ForegroundColor Cyan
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

# 3. 連續取樣 GPU Engine 即時使用率（Vulkan LLM 運算主要反映在 engtype_compute）
Write-Host ""
Write-Host "=== GPU 引擎即時負載取樣（共 $Samples 次，間隔 $IntervalSec 秒）===" -ForegroundColor Green
$gpuSamples = Get-Counter '\GPU Engine(*)\Utilization Percentage' -SampleInterval $IntervalSec -MaxSamples $Samples -ErrorAction SilentlyContinue

$tick = 0
foreach ($snap in $gpuSamples) {
    $tick++
    Write-Host ("--- 第 {0} 次取樣 ({1}) ---" -f $tick, $snap.Timestamp.ToString("HH:mm:ss")) -ForegroundColor Yellow
    $active = $snap.CounterSamples |
        Where-Object { $_.CookedValue -gt 0.5 } |
        Sort-Object CookedValue -Descending |
        Select-Object -First 8

    if (-not $active) {
        Write-Host "  (目前無高負載 GPU 引擎活動)" -ForegroundColor DarkGray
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

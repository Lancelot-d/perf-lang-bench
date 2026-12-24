<#
.SYNOPSIS
Runs the primes benchmark on the three APIs (Python, Rust, Go) in Docker and
samples CPU and memory of each container while k6 hits them.

.EXAMPLE
pwsh ./scripts/bench.ps1
pwsh ./scripts/bench.ps1 -Vus 100 -Duration 30s -Runs 1
pwsh ./scripts/bench.ps1 -Rate 1000     # same req/s for all APIs: compare CPU efficiency

Output: results/<timestamp>/ with samples.csv (raw docker stats),
windows.csv (start/end of each measured run), <label>.json (k6 summaries)
and summary.csv (per run and median per API).
cpu_ms_per_req = average CPU time spent per request (lower is more efficient).
#>
param(
    [int]$Vus = 50,
    [string]$Duration = '60s',
    [int]$N = 200000,
    [int]$Runs = 3,
    [int]$WarmupSeconds = 10,
    [int]$SampleIntervalMs = 1000,
    [int]$Rate = 0
)

$ErrorActionPreference = 'Stop'
# CSV output must use '.' decimals and ',' separators whatever the host locale.
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$targets = @(
    [pscustomobject]@{ Name = 'python'; Container = 'perf-python-api'; Url = 'http://python-api:8000' }
    [pscustomobject]@{ Name = 'rust';   Container = 'perf-rust-api';   Url = 'http://rust-api:8000' }
    [pscustomobject]@{ Name = 'go';     Container = 'perf-go-api';     Url = 'http://go-api:8000' }
)
$containers = @($targets | ForEach-Object { $_.Container })

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$runDir = Join-Path $root "results\$stamp"
New-Item -ItemType Directory -Force -Path $runDir | Out-Null
$samplesCsv = Join-Path $runDir 'samples.csv'
$windowsCsv = Join-Path $runDir 'windows.csv'
'timestamp,container,cpu_percent,mem_usage' | Set-Content $samplesCsv
'target,run,start,end' | Set-Content $windowsCsv
[pscustomobject]@{ Vus = $Vus; Duration = $Duration; N = $N; Runs = $Runs; WarmupSeconds = $WarmupSeconds; Rate = $Rate } |
    ConvertTo-Json | Set-Content (Join-Path $runDir 'config.json')

# k6 writes its JSON summary into this folder (mounted as /results in compose).
$env:RESULTS_DIR = $runDir

docker compose up -d --build python-api rust-api go-api
if ($LASTEXITCODE -ne 0) { throw 'docker compose up failed' }
Start-Sleep -Seconds 3

# Sampler job: one row per container every interval, until the job is stopped.
$sampler = Start-Job -ScriptBlock {
    param($csv, $names, $intervalMs)
    while ($true) {
        $ts = (Get-Date).ToString('o')
        docker stats --no-stream --format '{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}' @names 2>$null |
            ForEach-Object {
                $p = $_ -split '\|'
                if ($p.Count -eq 3) {
                    Add-Content -Path $csv -Value "$ts,$($p[0]),$($p[1].TrimEnd('%')),$($p[2])"
                }
            }
        Start-Sleep -Milliseconds $intervalMs
    }
} -ArgumentList $samplesCsv, $containers, $SampleIntervalMs

function Invoke-K6([pscustomobject]$t, [string]$label, [string]$duration) {
    docker compose --profile bench run --rm --no-deps `
        -e "TARGET=$($t.Url)" -e "VUS=$Vus" -e "DURATION=$duration" -e "N=$N" -e "RATE=$Rate" -e "LABEL=$label" k6
    if ($LASTEXITCODE -ne 0) { throw "k6 failed for $label" }
}

try {
    for ($run = 1; $run -le $Runs; $run++) {
        foreach ($t in $targets) {
            if ($WarmupSeconds -gt 0) {
                Invoke-K6 $t "warmup-$($t.Name)-run$run" "$($WarmupSeconds)s"
            }
            $start = (Get-Date).ToString('o')
            Invoke-K6 $t "$($t.Name)-run$run" $Duration
            $end = (Get-Date).ToString('o')
            "$($t.Name),$run,$start,$end" | Add-Content $windowsCsv
        }
    }
}
finally {
    Stop-Job $sampler -ErrorAction SilentlyContinue
    Remove-Job $sampler -Force -ErrorAction SilentlyContinue
}

# ---- Summary -------------------------------------------------------------

function ConvertTo-Mib([string]$usage) {
    # docker prints e.g. "12.5MiB / 512MiB"; keep the used part only.
    $used = ($usage -split ' / ')[0].Trim()
    if ($used -notmatch '^([\d.]+)\s*([A-Za-z]+)$') { return $null }
    $value = [double]$matches[1]
    switch ($matches[2].ToUpper()[0]) {
        'G' { return $value * 1024 }
        'M' { return $value }
        'K' { return $value / 1024 }
        default { return $value / 1048576 }
    }
}

function Get-Median($values) {
    $sorted = @($values | Where-Object { $null -ne $_ } | Sort-Object)
    $c = $sorted.Count
    if ($c -eq 0) { return $null }
    if ($c % 2 -eq 1) { return $sorted[($c - 1) / 2] }
    return ($sorted[$c / 2 - 1] + $sorted[$c / 2]) / 2
}

$samples = Import-Csv $samplesCsv
$windows = Import-Csv $windowsCsv

# CPU limit of each container (docker stats reports % per core, so 400% = 4 CPUs).
$cpuLimit = @{}
foreach ($t in $targets) {
    $nano = docker inspect --format '{{.HostConfig.NanoCpus}}' $t.Container
    $cpuLimit[$t.Name] = [double]$nano / 1e9
}

$rows = foreach ($w in $windows) {
    $t = $targets | Where-Object { $_.Name -eq $w.target }
    $s = [datetime]::Parse($w.start)
    $e = [datetime]::Parse($w.end)
    $own = $samples | Where-Object {
        $_.container -eq $t.Container -and
        [datetime]::Parse($_.timestamp) -ge $s -and
        [datetime]::Parse($_.timestamp) -le $e
    }
    $cpu = @($own | ForEach-Object { [double]$_.cpu_percent })
    $mem = @($own | ForEach-Object { ConvertTo-Mib $_.mem_usage })

    $k6 = Get-Content (Join-Path $runDir "$($w.target)-run$($w.run).json") -Raw | ConvertFrom-Json
    $m = $k6.metrics
    $cpuAvg = ($cpu | Measure-Object -Average).Average
    # CPU-seconds per request: average CPU share x test duration / requests.
    $cpuMsPerReq = $cpuAvg / 100 * ($k6.state.testRunDurationMs / 1000) * 1000 / $m.http_reqs.values.count
    [pscustomobject]@{
        target      = $w.target
        run         = [int]$w.run
        req_per_s   = [math]::Round($m.http_reqs.values.rate, 1)
        p95_ms      = [math]::Round($m.http_req_duration.values.'p(95)', 2)
        p99_ms      = [math]::Round($m.http_req_duration.values.'p(99)', 2)
        failed_rate = [math]::Round($m.http_req_failed.values.rate, 4)
        cpu_avg_pct = [math]::Round($cpuAvg, 1)
        cpu_max_pct = [math]::Round(($cpu | Measure-Object -Maximum).Maximum, 1)
        cpu_of_limit_pct = [math]::Round($cpuAvg / $cpuLimit[$w.target], 1)
        cpu_ms_per_req = [math]::Round($cpuMsPerReq, 3)
        mem_avg_mib = [math]::Round(($mem | Where-Object { $null -ne $_ } | Measure-Object -Average).Average, 1)
        mem_max_mib = [math]::Round(($mem | Where-Object { $null -ne $_ } | Measure-Object -Maximum).Maximum, 1)
    }
}

$summaryCsv = Join-Path $runDir 'summary.csv'
$rows | Export-Csv -NoTypeInformation -Delimiter "," -Path $summaryCsv

$medians = foreach ($t in $targets) {
    $r = @($rows | Where-Object { $_.target -eq $t.Name })
    [pscustomobject]@{
        target      = $t.Name
        req_per_s   = Get-Median ($r.req_per_s)
        p95_ms      = Get-Median ($r.p95_ms)
        p99_ms      = Get-Median ($r.p99_ms)
        cpu_avg_pct = Get-Median ($r.cpu_avg_pct)
        cpu_max_pct = Get-Median ($r.cpu_max_pct)
        cpu_of_limit_pct = Get-Median ($r.cpu_of_limit_pct)
        cpu_ms_per_req = Get-Median ($r.cpu_ms_per_req)
        mem_avg_mib = Get-Median ($r.mem_avg_mib)
        mem_max_mib = Get-Median ($r.mem_max_mib)
    }
}
$medians | Export-Csv -NoTypeInformation -Delimiter "," -Path (Join-Path $runDir 'medians.csv')

Write-Host ''
Write-Host "Per run ($summaryCsv):"
$rows | Format-Table -AutoSize
Write-Host 'Median across runs:'
$medians | Format-Table -AutoSize
Write-Host "Results: $runDir"
& (Join-Path $PSScriptRoot 'dashboard.ps1') -Session (Split-Path $runDir -Leaf)

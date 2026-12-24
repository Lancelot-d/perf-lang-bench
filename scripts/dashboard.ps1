<#
.SYNOPSIS
Builds results/<timestamp>/dashboard.html for each session (or one session with -Session).
.EXAMPLE
pwsh ./scripts/dashboard.ps1
pwsh ./scripts/dashboard.ps1 -Session 20261223-220455
#>
param([string]$Session)

$ErrorActionPreference = 'Stop'
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
$root = Split-Path -Parent $PSScriptRoot
$resultsDir = Join-Path $root 'results'
$order = @('python', 'rust', 'go')

function Get-Median($values) {
    $sorted = @($values | Where-Object { $null -ne $_ } | Sort-Object)
    $c = $sorted.Count
    if ($c -eq 0) { return $null }
    if ($c % 2 -eq 1) { return $sorted[($c - 1) / 2] }
    return ($sorted[$c / 2 - 1] + $sorted[$c / 2]) / 2
}

function Get-Med($rows, [string]$col) {
    Get-Median ($rows | ForEach-Object { [double]$_.$col })
}

function Get-Stats($rows) {
    foreach ($t in $order) {
        $r = @($rows | Where-Object { $_.target -eq $t })
        if ($r.Count -eq 0) { continue }
        [pscustomobject]@{
            target           = $t
            req_per_s        = Get-Med $r 'req_per_s'
            p95_ms           = Get-Med $r 'p95_ms'
            p99_ms           = Get-Med $r 'p99_ms'
            cpu_of_limit_pct = Get-Med $r 'cpu_of_limit_pct'
            cpu_ms_per_req   = Get-Med $r 'cpu_ms_per_req'
            mem_max_mib      = Get-Med $r 'mem_max_mib'
        }
    }
}

function Format-Num($v, [int]$digits) {
    if ($null -eq $v) { return '-' }
    return [math]::Round([double]$v, $digits)
}

$metricHelp = @{
    req_per_s   = 'Completed requests per second (k6 http_reqs rate) during the measured run. Higher is better.'
    p95_ms      = '95th percentile of request duration in ms. 95% of requests were this fast or faster. Lower is better.'
    p99_ms      = '99th percentile of request duration in ms. Lower is better.'
    failed      = 'Share of requests that failed (non-2xx or network error). Should be 0.'
    cpu_avg     = 'Average container CPU during the run, in % of one core. 400% = 4 cores, the limit.'
    cpu_limit   = 'Average container CPU as a share of its CPU limit (4 cores), 0 to 100%.'
    cpu_ms      = 'CPU time spent per request: average CPU share x run time / requests. Lower is more efficient.'
    mem_max     = 'Highest container memory use during the run, in MiB, out of the 1 GiB limit.'
    run         = 'Measured run number. Warm-up runs are not listed.'
}

function Th([string]$key, [string]$label) {
    "<th title=`"$($metricHelp[$key])`">$label</th>"
}

function Help([string]$text) {
    "<span class=help title=`"$text`">?</span>"
}

function Get-Summary($c) {
    if (-not $c) { return 'Config not recorded' }
    if ($c.Rate -gt 0) { return "Open loop at $($c.Rate) req/s, duration $($c.Duration), N=$($c.N), $($c.Runs) runs, warm-up $($c.WarmupSeconds)s" }
    return "Closed loop, $($c.Vus) VUs, duration $($c.Duration), N=$($c.N), $($c.Runs) runs, warm-up $($c.WarmupSeconds)s"
}

function Write-Medians($stats) {
    $max = ($stats | Measure-Object -Property req_per_s -Maximum).Maximum
    $lines = foreach ($x in $stats) {
        $pct = if ($max -gt 0) { [math]::Round($x.req_per_s / $max * 100, 1) } else { 0 }
        "<tr><td class=left>$($x.target)</td>" +
        "<td class=bar><span style=`"width:$pct%`"></span><b>$(Format-Num $x.req_per_s 0)</b></td>" +
        "<td>$(Format-Num $x.p95_ms 2)</td><td>$(Format-Num $x.p99_ms 2)</td>" +
        "<td>$(Format-Num $x.cpu_of_limit_pct 1)</td><td>$(Format-Num $x.cpu_ms_per_req 3)</td>" +
        "<td>$(Format-Num $x.mem_max_mib 1)</td></tr>"
    }
    '<table><tr><th class=left>api</th>' + (Th 'req_per_s' 'req/s') + (Th 'p95_ms' 'p95 ms') + (Th 'p99_ms' 'p99 ms') +
    (Th 'cpu_limit' 'CPU % of limit') + (Th 'cpu_ms' 'CPU ms/req') + (Th 'mem_max' 'mem max MiB') + '</tr>' +
    ($lines -join "`n") + '</table>'
}

function Write-Runs($rows) {
    $lines = foreach ($r in $rows) {
        "<tr><td class=left>$($r.target)</td><td>$($r.run)</td><td>$(Format-Num $r.req_per_s 0)</td>" +
        "<td>$(Format-Num $r.p95_ms 2)</td><td>$(Format-Num $r.p99_ms 2)</td><td>$(Format-Num $r.failed_rate 4)</td>" +
        "<td>$(Format-Num $r.cpu_avg_pct 1)</td><td>$(Format-Num $r.cpu_ms_per_req 3)</td><td>$(Format-Num $r.mem_max_mib 1)</td></tr>"
    }
    '<table><tr><th class=left>api</th>' + (Th 'run' 'run') + (Th 'req_per_s' 'req/s') + (Th 'p95_ms' 'p95 ms') + (Th 'p99_ms' 'p99 ms') +
    (Th 'failed' 'failed') + (Th 'cpu_avg' 'CPU avg %') + (Th 'cpu_ms' 'CPU ms/req') + (Th 'mem_max' 'mem max MiB') + '</tr>' +
    ($lines -join "`n") + '</table>'
}

$dirs = if ($Session) { Get-Item (Join-Path $resultsDir $Session) } else { Get-ChildItem $resultsDir -Directory | Sort-Object Name }

foreach ($dir in $dirs) {
    $csv = Join-Path $dir.FullName 'summary.csv'
    if (-not (Test-Path $csv)) { continue }
    $cfgPath = Join-Path $dir.FullName 'config.json'
    $cfg = if (Test-Path $cfgPath) { Get-Content $cfgPath -Raw | ConvertFrom-Json } else { $null }
    $rows = @(Import-Csv $csv)
    $sorted = $rows | Sort-Object { [array]::IndexOf($order, $_.target) }, { [int]$_.run }
    $medians = Write-Medians (Get-Stats $rows)
    $runs = Write-Runs $sorted

    $html = @"
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Perf lang bench $($dir.Name)</title>
<style>
body { font: 14px system-ui, sans-serif; margin: 24px; color: #1d1d1f; }
h1 { font-size: 20px; margin-bottom: 4px; }
h2 { font-size: 16px; margin: 28px 0 4px; }
table { border-collapse: collapse; width: 100%; }
th, td { text-align: right; padding: 6px 10px; border-bottom: 1px solid #e5e5e5; white-space: nowrap; }
th { font-weight: 600; color: #6e6e73; }
.left { text-align: left; }
.bar { position: relative; min-width: 180px; }
.bar span { position: absolute; left: 0; top: 3px; bottom: 3px; background: #dbe7f6; }
.bar b { position: relative; font-weight: 600; }
.muted { color: #6e6e73; margin: 0 0 8px; }
th[title] { cursor: help; text-decoration: underline dotted #9a9aa0; text-underline-offset: 3px; }
.help { display: inline-block; width: 16px; height: 16px; margin-left: 6px; border: 1px solid #9a9aa0; border-radius: 50%; color: #6e6e73; font-size: 11px; font-weight: 600; line-height: 16px; text-align: center; vertical-align: middle; cursor: help; }
</style>
</head>
<body>
<h1>Perf lang bench &middot; $($dir.Name)</h1>
<p class=muted>$(Get-Summary $cfg) &middot; generated $(Get-Date -Format 'yyyy-MM-dd HH:mm')</p>
<h2>Medians across runs $(Help 'Median of each metric over the measured runs, per API. Bars show req/s relative to the fastest API. Hover a column name for its meaning.')</h2>
$medians
<h2>Runs $(Help 'Each measured run for each API, warm-up excluded. Use it to see run-to-run spread. Hover a column name for its meaning.')</h2>
$runs
<p class=muted>Higher req/s and lower CPU ms/req are better. Bars are relative to the highest req/s.</p>
</body>
</html>
"@

    $out = Join-Path $dir.FullName 'dashboard.html'
    Set-Content -Path $out -Value $html -Encoding utf8
    Write-Host "Dashboard: $out"
}

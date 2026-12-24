# Perf lang bench: Python vs Rust vs Go

Local Docker benchmark of the same HTTP API in three languages. Not deployed.

## Scenario

| Impl | Framework | Port | Container |
|---|---|---|---|
| Python | FastAPI + uvicorn, 4 workers | 8001 | `perf-python-api` |
| Rust | axum + tokio | 8002 | `perf-rust-api` |
| Go | net/http | 8003 | `perf-go-api` |

Routes: `GET /health`, `GET /primes/{n}` (π(n), sieve, `0 <= n <= 1000000`).
Load test uses `/primes/200000`. Every container: 4 CPUs, 1 GiB, no swap.

## Run (Docker, Windows)

Requires Docker Desktop.

```powershell
cd perf-lang-bench
powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/bench.ps1
```

### Options

| Option | Default | What it does |
|---|---|---|
| `-Vus` | 50 | Virtual users in closed-loop mode. Each sends the next request as soon as the last returns, so this measures maximum throughput. Ignored when `-Rate` > 0. |
| `-Duration` | `60s` | Length of each measured run. Warm-up uses `-WarmupSeconds`. |
| `-N` | 200000 | Value of `n` in `GET /primes/{n}`. Must be 0 to 1000000. |
| `-Runs` | 3 | Repetitions per API. `medians.csv` takes the median across these. |
| `-WarmupSeconds` | 10 | Unmeasured load before each measured run. 0 skips it. |
| `-SampleIntervalMs` | 1000 | How often `docker stats` is sampled into `samples.csv`. |
| `-Rate` | 0 | Requests per second in open-loop mode. Every API gets the same rate. 0 = closed loop. |

### Presets

- **Capacity** (how much each API serves when CPU is the limit):
  `-Vus 200 -Runs 3 -Duration 60s -WarmupSeconds 10`
  Compare `req/s` and `cpu_of_limit_pct` in `summary.csv`.
- **Equal load** (same work for each API, so efficiency is comparable):
  `-Rate 1000`
  Compare `cpu_ms_per_req` in `medians.csv`.

## Output

`results/<timestamp>/` (git-ignored): `config.json`, `samples.csv`, `windows.csv`,
`summary.csv`, `medians.csv`, `<target>-run<n>.json`.

Each run writes `results/<timestamp>/dashboard.html` at the end. To rebuild all or one:
`powershell -NoProfile -ExecutionPolicy Bypass -File ./scripts/dashboard.ps1 [-Session <timestamp>]`.

Stop the stack: `docker compose down`.

Record hardware and Docker version with every result. Docker Desktop runs Linux
containers in a VM, so compare results relative to each other, not as absolute numbers.

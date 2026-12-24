# Python API (local debug, no Docker)

FastAPI + uvicorn (`[standard]`, for uvloop and httptools) with 4 workers in Docker.
Local debug runs a single reload-enabled server.

```bash
cd perf-lang-bench/python
uv sync --python 3.12
uv run --python 3.12 python run_dev.py             # reload on
uv run --python 3.12 python run_dev.py --no-reload # for the debugger
```

Listens on `127.0.0.1:8000`. `--python 3.12` is required when a global `UV_PYTHON`
points to an older interpreter (the project needs >= 3.12).

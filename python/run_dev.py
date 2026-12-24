"""Local dev launcher for Windows (same convention as professional-blog/backend).

Usage (from perf-lang-bench/python):
    uv run python run_dev.py
    uv run python run_dev.py --no-reload   # for the debugger
"""

import sys

import app.winloop  # noqa: F401  (applies Windows event loop policy on import)


def main() -> None:
    import uvicorn

    reload = "--no-reload" not in sys.argv
    uvicorn.run(
        "app.main:app",
        host="127.0.0.1",
        port=8000,
        reload=reload,
    )


if __name__ == "__main__":
    main()

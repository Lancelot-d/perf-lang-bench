"""Benchmark API: CPU-bound prime counting (same contract in Python, Rust and Go)."""

from fastapi import FastAPI
from fastapi.responses import JSONResponse

MAX_N = 1_000_000

app = FastAPI()


def count_primes(n: int) -> int:
    """Count primes <= n with a sieve of Eratosthenes."""
    if n < 2:
        return 0
    is_prime = bytearray([1]) * (n + 1)
    is_prime[0] = 0
    is_prime[1] = 0
    i = 2
    while i * i <= n:
        if is_prime[i]:
            is_prime[i * i :: i] = bytes(len(range(i * i, n + 1, i)))
        i += 1
    return sum(is_prime)


@app.get("/health")
def health() -> dict:
    return {"status": "ok"}


@app.get("/primes/{n}")
def primes(n: int):
    if n < 0 or n > MAX_N:
        return JSONResponse({"error": f"n must be between 0 and {MAX_N}"}, status_code=400)
    return {"n": n, "count": count_primes(n)}

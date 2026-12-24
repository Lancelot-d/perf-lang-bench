//! Benchmark API: CPU-bound prime counting (same contract in Python, Rust and Go).

use axum::{
    extract::Path,
    http::StatusCode,
    response::{IntoResponse, Json, Response},
    routing::get,
    Router,
};
use serde_json::{json, Value};

const MAX_N: u64 = 1_000_000;

/// Count primes <= n with a sieve of Eratosthenes.
fn count_primes(n: usize) -> u64 {
    if n < 2 {
        return 0;
    }
    let mut is_prime = vec![true; n + 1];
    is_prime[0] = false;
    is_prime[1] = false;
    let mut i = 2;
    while i * i <= n {
        if is_prime[i] {
            let mut j = i * i;
            while j <= n {
                is_prime[j] = false;
                j += i;
            }
        }
        i += 1;
    }
    is_prime.iter().filter(|&&p| p).count() as u64
}

async fn health() -> Json<Value> {
    Json(json!({ "status": "ok" }))
}

async fn primes(Path(n): Path<u64>) -> Response {
    if n > MAX_N {
        let body = json!({ "error": format!("n must be between 0 and {MAX_N}") });
        return (StatusCode::BAD_REQUEST, Json(body)).into_response();
    }
    Json(json!({ "n": n, "count": count_primes(n as usize) })).into_response()
}

#[tokio::main]
async fn main() {
    let app = Router::new()
        .route("/health", get(health))
        .route("/primes/:n", get(primes));
    let listener = tokio::net::TcpListener::bind("0.0.0.0:8000")
        .await
        .expect("bind 0.0.0.0:8000");
    axum::serve(listener, app).await.expect("server error");
}

// Benchmark API: CPU-bound prime counting (same contract in Python, Rust and Go).
package main

import (
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"strconv"
)

const maxN = 1_000_000

// countPrimes counts primes <= n with a sieve of Eratosthenes.
func countPrimes(n int) int {
	if n < 2 {
		return 0
	}
	isPrime := make([]bool, n+1)
	for i := 2; i <= n; i++ {
		isPrime[i] = true
	}
	for i := 2; i*i <= n; i++ {
		if isPrime[i] {
			for j := i * i; j <= n; j += i {
				isPrime[j] = false
			}
		}
	}
	count := 0
	for _, p := range isPrime {
		if p {
			count++
		}
	}
	return count
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func main() {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	mux.HandleFunc("GET /primes/{n}", func(w http.ResponseWriter, r *http.Request) {
		n, err := strconv.Atoi(r.PathValue("n"))
		if err != nil || n < 0 || n > maxN {
			writeJSON(w, http.StatusBadRequest, map[string]string{
				"error": fmt.Sprintf("n must be between 0 and %d", maxN),
			})
			return
		}
		writeJSON(w, http.StatusOK, map[string]int{"n": n, "count": countPrimes(n)})
	})

	log.Fatal(http.ListenAndServe(":8000", mux))
}

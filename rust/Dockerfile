FROM rust:1.85-bookworm AS build

WORKDIR /app
COPY Cargo.toml Cargo.lock ./
COPY src ./src
RUN cargo build --release --locked

FROM debian:bookworm-slim

COPY --from=build /app/target/release/perf-rust-api /usr/local/bin/perf-rust-api

EXPOSE 8000
CMD ["/usr/local/bin/perf-rust-api"]

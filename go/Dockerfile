FROM golang:1.25-bookworm AS build

WORKDIR /app
COPY go.mod ./
COPY main.go ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/perf-go-api .

FROM gcr.io/distroless/static-debian12

COPY --from=build /out/perf-go-api /usr/local/bin/perf-go-api

EXPOSE 8000
ENTRYPOINT ["/usr/local/bin/perf-go-api"]

# HMLS: HAProxy metrics and logs stack

[![CI](https://github.com/wubeZ/haproxy-metrics-logs-stack/actions/workflows/ci.yml/badge.svg)](https://github.com/wubeZ/haproxy-metrics-logs-stack/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A Docker Compose stack that puts HAProxy in front of four demo backends and sends its metrics to Prometheus and its access logs to Loki. Grafana starts with a ready-made dashboard, so you can see traffic, errors, latency and backend health a minute after cloning.

You can put the same setup in front of any web application. HAProxy spreads requests across several app servers, checks each one every 2 seconds, and stops sending traffic to a server that fails. Every request is recorded, so you can watch error rates and response times as they happen and find the exact requests behind a spike.

![The Grafana dashboard under test traffic: one backend is stopped, Servers up drops to 3 and its health turns red, then it is started again and recovers](docs/demo.gif)

## Quick start

You need Docker with Compose v2, `make` and `curl`.

```bash
git clone https://github.com/wubeZ/haproxy-metrics-logs-stack.git
cd haproxy-metrics-logs-stack
make up        # build and start everything, waits until healthy
make traffic   # send 60 seconds of mixed requests through HAProxy
```

Open <http://localhost:3000>. The HAProxy overview dashboard is the home page and needs no login. To edit dashboards, sign in as `admin` with password `admin`.

![HAProxy overview dashboard in Grafana](docs/dashboard.png)

`make down` stops the stack and keeps its data. `make clean` also deletes the data volumes.

## How it works

```mermaid
flowchart LR
    client([Client]) -->|":80"| haproxy[HAProxy]
    haproxy --> apps["backend-app1 to backend-app4"]
    prometheus[Prometheus] -->|"scrapes :8405/metrics"| haproxy
    haproxy -.->|"JSON access log on stdout"| docker[(Docker)]
    alloy[Grafana Alloy] -->|"reads through docker.sock"| docker
    alloy -->|pushes| loki[Loki]
    grafana[Grafana] --> prometheus
    grafana --> loki
```

Metrics come from HAProxy's built-in Prometheus exporter. Prometheus scrapes it every 5 seconds.

Logs take a different path. HAProxy writes one JSON object per request to stdout:

```json
{"client_ip": "172.18.0.1", "frontend": "http80", "backend": "all_servers", "server": "app3", "method": "GET", "path": "/api/slow", "status": 200, "bytes": 232, "time_total_ms": 282, "time_response_ms": 282, "termination_state": "--"}
```

Alloy reads the HAProxy container's output through the Docker socket, adds a `level` label (`error` for 5xx, `warn` for 4xx, `info` otherwise) and pushes the lines to Loki. Because each line is JSON, LogQL can filter on any field with `| json`.

## Services

| Service | URL | Purpose |
| --- | --- | --- |
| HAProxy | <http://localhost> | Load balancer in front of the four backends |
| HAProxy stats | <http://localhost:8404/stats> | HAProxy's built-in status page |
| HAProxy metrics | <http://localhost:8405/metrics> | Prometheus exporter |
| Grafana | <http://localhost:3000> | Dashboard and log explorer |
| Prometheus | <http://localhost:9090> | Metrics storage and queries |
| Loki | <http://localhost:3100> | Log storage and queries |
| Alloy | <http://localhost:12345> | Log pipeline UI, useful for debugging |

The backends don't publish ports, so all traffic goes through HAProxy.

## Routing

HAProxy's config is in [`haproxy/haproxy.cfg`](haproxy/haproxy.cfg).

| Request | Result |
| --- | --- |
| Path ends with `/app1` | `app1_servers` (backend-app1, backend-app2) |
| Path ends with `/app2` | `app2_servers` (backend-app3, backend-app4) |
| Path starts with `/admin` | 403, blocked by HAProxy |
| Anything else | `all_servers` (all four backends, round robin) |

HAProxy checks each backend's `/healthz` endpoint every 2 seconds and stops sending traffic to a server after two failed checks. If a connection fails before then, HAProxy retries it on another server.

The demo backends also serve `/api/slow`, which responds after 50 to 800 ms, and `/api/flaky`, which returns a 500 for 20% of requests. `make traffic` calls both so the latency and error panels have data.

## Example queries

Use these in Grafana's Explore view, or in Prometheus at <http://localhost:9090>.

PromQL:

```promql
# Requests per second by status class
sum by (code) (rate(haproxy_frontend_http_responses_total{proxy="http80"}[1m]))

# Servers that pass health checks
haproxy_server_status{state="UP"} == 1
```

LogQL:

```logql
# All 5xx responses
{job="haproxy", level="error"}

# Requests slower than 500 ms
{job="haproxy"} | json | time_total_ms > 500

# 95th percentile latency per backend, from the logs
quantile_over_time(0.95, {job="haproxy"} | json | unwrap time_total_ms [1m]) by (backend)
```

## Make targets

| Target | What it does |
| --- | --- |
| `make up` | Build and start the stack, and wait until every container is healthy |
| `make down` | Stop the stack and keep its data |
| `make traffic` | Send mixed traffic through HAProxy. Set the length with `DURATION=300` |
| `make check` | Validate the HAProxy, Prometheus, Alloy and Compose configs |
| `make smoke` | Test a running stack end to end |
| `make logs` | Follow logs from all containers |
| `make clean` | Stop the stack and delete its data volumes |

## Changing the setup

The configs are mounted into the containers, so after an edit you only need to restart the affected service:

```bash
docker compose restart haproxy   # after editing haproxy/haproxy.cfg
docker compose restart alloy     # after editing alloy/config.alloy
```

Run `make check` before restarting to catch syntax errors. To change the dashboard, edit it in Grafana, export the JSON and save it to `grafana/dashboards/haproxy.json`.

## Troubleshooting

**"Port is already allocated" on `make up`.** Another program is using port 80, 3000, 3100, 8404, 8405, 9090 or 12345. Stop that program, or change the host side of the port mapping in `docker-compose.yml`.

**Empty log panels.** Open the Alloy UI at <http://localhost:12345> and check that `loki.source.docker.haproxy` is healthy. Alloy needs read access to `/var/run/docker.sock`. With rootless Docker or Podman, the socket is at a different path, so update the volume in `docker-compose.yml`.

**Empty metric panels.** Open <http://localhost:9090/targets> and check that the `haproxy` target is up.

## Project layout

```
.
├── alloy/config.alloy             # Log pipeline from Docker to Loki
├── docs/                          # README images and the script that records the demo GIF
├── grafana/
│   ├── dashboards/haproxy.json    # HAProxy overview dashboard
│   └── provisioning/              # Data sources and dashboard loader
├── haproxy/haproxy.cfg            # Routing, health checks, log format
├── loki/loki-config.yml           # Single-node Loki with 7-day retention
├── prometheus/prometheus.yml      # Scrape config
├── scripts/
│   ├── smoke-test.sh              # End-to-end check used by CI
│   └── traffic.sh                 # Traffic generator
├── test-app/                      # Demo backend (Node.js and Express)
├── docker-compose.yml
└── Makefile
```

## License

[MIT](LICENSE)

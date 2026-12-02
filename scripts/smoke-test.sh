#!/usr/bin/env bash
# Check that a running stack works end to end: HAProxy routes traffic,
# Prometheus scrapes HAProxy, Alloy ships logs to Loki, and Grafana
# has its data sources and dashboard.
#
# Usage: start the stack with `make up`, then run scripts/smoke-test.sh

set -euo pipefail

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok    $*"; }

# Retry a command for up to 60 seconds.
retry() {
  local deadline=$((SECONDS + 60))
  until "$@" >/dev/null 2>&1; do
    ((SECONDS < deadline)) || return 1
    sleep 2
  done
}

expect_status() {
  local path="$1" want="$2" got
  got=$(curl -s -o /dev/null -w '%{http_code}' "http://localhost${path}")
  [[ "$got" == "$want" ]] || fail "GET ${path} returned ${got}, expected ${want}"
  pass "GET ${path} returns ${want}"
}

expect_status / 200
expect_status /app1 200
expect_status /app2 200
expect_status /admin 403
expect_status /missing 404

# Send enough traffic for Prometheus and Loki to have something to show.
./scripts/traffic.sh 10 >/dev/null

prometheus_has_haproxy() {
  curl -sfG http://localhost:9090/api/v1/query \
    --data-urlencode 'query=sum(haproxy_frontend_http_requests_total{proxy="http80"}) > 0' |
    grep -q '"value"'
}
retry prometheus_has_haproxy || fail "Prometheus has no HAProxy request metrics"
pass "Prometheus scrapes HAProxy"

servers_up() {
  curl -sfG http://localhost:9090/api/v1/query \
    --data-urlencode 'query=count(max by (server) (haproxy_server_status{state="UP"} == 1)) == 4' |
    grep -q '"value"'
}
retry servers_up || fail "not all 4 backend servers are UP"
pass "all 4 backend servers are UP"

loki_has_logs() {
  curl -sfG http://localhost:3100/loki/api/v1/query \
    --data-urlencode 'query=sum(count_over_time({job="haproxy", level="warn"} | json | status="403" [5m]))' |
    grep -q '"value"'
}
retry loki_has_logs || fail "Loki has no parsed HAProxy access logs"
pass "Loki receives parsed HAProxy logs with levels"

curl -sf http://localhost:3000/api/datasources/uid/prometheus >/dev/null -u admin:admin ||
  fail "Grafana has no Prometheus data source"
curl -sf http://localhost:3000/api/datasources/uid/loki >/dev/null -u admin:admin ||
  fail "Grafana has no Loki data source"
curl -sf http://localhost:3000/api/dashboards/uid/hmls-haproxy >/dev/null ||
  fail "Grafana dashboard is missing or not visible to anonymous users"
pass "Grafana has both data sources and the dashboard"

echo "All checks passed."

#!/usr/bin/env bash
# Send a mix of requests through HAProxy so the dashboard has data.
#
# Usage: scripts/traffic.sh [seconds] [base_url]
#   seconds   how long to run (default 60)
#   base_url  HAProxy address (default http://localhost)

set -euo pipefail

duration="${1:-60}"
base_url="${2:-http://localhost}"

# Weighted list: paths that appear more often get more traffic.
paths=(
  / / / /
  /app1 /app1 /app1
  /app2 /app2 /app2
  /api/slow /api/slow
  /api/flaky /api/flaky /api/flaky
  /admin
  /missing
)

end=$((SECONDS + duration))
sent=0

echo "Sending traffic to ${base_url} for ${duration}s. Press Ctrl+C to stop."

while ((SECONDS < end)); do
  # Five requests in parallel per round, about 25 requests per second.
  for _ in 1 2 3 4 5; do
    path="${paths[RANDOM % ${#paths[@]}]}"
    curl -s -o /dev/null --max-time 5 "${base_url}${path}" &
  done
  wait
  sent=$((sent + 5))
  sleep 0.2
done

echo "Sent ${sent} requests."

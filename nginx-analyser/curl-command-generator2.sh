#!/bin/bash

# -------------------------------------------------------
# scenarios.sh
# Simulates realistic nginx traffic scenarios:
#   1. Normal mixed traffic
#   2. Brute force / credential stuffing
#   3. Port scanning / path probing
#   4. DDoS flood
#   5. Server errors (500, 502, 503, 504)
#   6. Rate limiting (429)
#
# Usage: ./scenarios.sh [HOST]
# Default host: http://localhost:80
# -------------------------------------------------------

HOST="${1:-http://localhost:80}"

# All IPs in range 192.168.11.30-40
IPS=(
    "192.168.11.30" "192.168.11.31" "192.168.11.32"
    "192.168.11.33" "192.168.11.34" "192.168.11.35"
    "192.168.11.36" "192.168.11.37" "192.168.11.38"
    "192.168.11.39" "192.168.11.40"
)

# Single attacker IP used for brute force and scanning
ATTACKER_IP="192.168.11.30"

random_ip() {
    echo "${IPS[$RANDOM % ${#IPS[@]}]}"
}

req() {
    local IP="$1"
    local METHOD="$2"
    local URL="$3"
    local EXTRA="${4:-}"
    curl --interface "$IP" \
         -X "$METHOD" \
         -u user1:Welcome1 \
         -s -o /dev/null \
         $EXTRA \
         "$HOST$URL"
}

echo ""
echo "========================================"
echo "  nginx Scenario Log Generator"
echo "  Target: $HOST"
echo "========================================"
echo ""

# -------------------------------------------------------
# SCENARIO 1 — Normal mixed traffic
# Realistic day-to-day requests from various IPs
# -------------------------------------------------------
echo "[1/6] Normal mixed traffic..."

NORMAL_URLS=(
    "/test/200" "/test/200" "/test/200" "/test/200"
    "/test/201" "/test/301"
    "/test/404" "/test/404"
)

for i in $(jot -r 30 0 10); do
    URL="${NORMAL_URLS[$RANDOM % ${#NORMAL_URLS[@]}]}"
    req "$(random_ip)" "GET" "$URL"
done

echo "    done — 30 normal requests"
sleep 1

# -------------------------------------------------------
# SCENARIO 2 — Brute force / credential stuffing
# Same IP hammering /authenticate with bad credentials
# -------------------------------------------------------
echo "[2/6] Brute force attack from $ATTACKER_IP..."

for i in $(seq 1 25); do
    req "$ATTACKER_IP" "POST" "/test/401"
done

# also mix in a few from other IPs to simulate credential stuffing
for i in $(seq 1 10); do
    req "$(random_ip)" "POST" "/test/401"
done

echo "    done — 35 failed auth attempts"
sleep 1

# -------------------------------------------------------
# SCENARIO 3 — Port scanning / path probing
# Attacker probing for common vulnerable paths
# -------------------------------------------------------
echo "[3/6] Path probing / scanning from $ATTACKER_IP..."

PROBE_PATHS=(
    "/.env"
    "/wp-login.php"
    "/wp-admin"
    "/phpmyadmin"
    "/admin/login"
    "/admin/config"
    "/.git/config"
    "/etc/passwd"
    "/config.php"
    "/backup.sql"
    "/.htaccess"
    "/shell.php"
    "/xmlrpc.php"
    "/actuator/env"
    "/api/v1/admin"
    "/console"
    "/manager/html"
    "/.DS_Store"
    "/server-status"
    "/debug"
)

for path in "${PROBE_PATHS[@]}"; do
    req "$ATTACKER_IP" "GET" "$path"
done

# second pass from a different IP
for path in "${PROBE_PATHS[@]:0:10}"; do
    req "192.168.11.31" "GET" "$path"
done

echo "    done — ${#PROBE_PATHS[@]} probe paths hit"
sleep 1

# -------------------------------------------------------
# SCENARIO 4 — DDoS flood
# High volume of requests from ALL IPs simultaneously
# -------------------------------------------------------
echo "[4/6] DDoS flood simulation..."

for i in $(jot -r 60 0 10); do
    IP="${IPS[$i % ${#IPS[@]}]}"
    req "$IP" "GET" "/test/200"
done

# also flood with 429s to simulate rate limiting kicking in
for i in $(jot -r 20 0 10); do
    req "$(random_ip)" "GET" "/test/429"
done

echo "    done — 80 flood requests"
sleep 1

# -------------------------------------------------------
# SCENARIO 5 — Server errors
# Backend issues causing 500, 502, 503, 504
# -------------------------------------------------------
echo "[5/6] Server error simulation..."

SERVER_ERROR_URLS=(
    "/test/500"
    "/test/502"
    "/test/503"
    "/test/504"
)

for i in $(seq 1 20); do
    URL="${SERVER_ERROR_URLS[$RANDOM % ${#SERVER_ERROR_URLS[@]}]}"
    req "$(random_ip)" "GET" "$URL"
done

echo "    done — 20 server errors"
sleep 1

# -------------------------------------------------------
# SCENARIO 6 — Rate limiting
# Rapid burst from same IP to trigger 429
# -------------------------------------------------------
echo "[6/6] Rate limiting burst..."

for i in $(seq 1 30); do
    req "$ATTACKER_IP" "GET" "/test/429"
done

# also from a few other IPs
for i in $(seq 1 10); do
    req "$(random_ip)" "GET" "/test/429"
done

echo "    done — 40 rate-limited requests"

echo ""
echo "========================================"
echo "  All scenarios complete"
echo "  Check your dashboard at http://localhost:5173"
echo "========================================"
echo ""

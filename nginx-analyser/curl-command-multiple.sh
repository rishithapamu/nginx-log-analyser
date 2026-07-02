#!/bin/bash

# -------------------------------------------------------
# generate_logs.sh
# Simulates 5 different machines each with their own
# IP range, traffic pattern, and scenario.
#
# Machine profiles:
#   web-01  — healthy production server (mostly 200s)
#   web-02  — under brute force attack (lots of 401s)
#   web-03  — server having issues (lots of 500s)
#   web-04  — being port scanned / probed
#   web-05  — DDoS target (flood from many IPs)
#
# All writes go to one combined log file.
#
# Usage: ./generate_logs.sh [HOST]
# Default: http://localhost:80
# -------------------------------------------------------

HOST="${1:-http://localhost:80}"
LOG_PATH="/Users/rishithapamu/homeproject/nginx/install/logs/combined.log"

# -------------------------------------------------------
# IP ranges per machine
# -------------------------------------------------------

# web-01: healthy users — 10.0.1.x
WEB01_IPS=("10.0.1.10" "10.0.1.11" "10.0.1.12" "10.0.1.13" "10.0.1.14")

# web-02: attacker doing brute force — single IP + a few others
WEB02_ATTACKER="10.0.2.99"
WEB02_IPS=("10.0.2.99" "10.0.2.100" "10.0.2.101")

# web-03: internal IPs seeing server errors
WEB03_IPS=("10.0.3.20" "10.0.3.21" "10.0.3.22")

# web-04: scanner probing paths
WEB04_SCANNER="10.0.4.55"
WEB04_IPS=("10.0.4.55" "10.0.4.56")

# web-05: DDoS — flood from many IPs
WEB05_IPS=(
    "192.168.11.30" "192.168.11.31" "192.168.11.32"
    "192.168.11.33" "192.168.11.34" "192.168.11.35"
    "192.168.11.36" "192.168.11.37" "192.168.11.38"
    "192.168.11.39" "192.168.11.40"
)

random_from() {
    local arr=("$@")
    echo "${arr[$RANDOM % ${#arr[@]}]}"
}

req() {
    local IP="$1"
    local METHOD="$2"
    local URL="$3"
    curl --interface "$IP" \
         -X "$METHOD" \
         -u user1:Welcome1 \
         -s -o /dev/null \
         "$HOST$URL"
}

echo ""
echo "========================================"
echo "  Multi-Machine Log Simulator"
echo "  Target: $HOST"
echo "  Log:    $LOG_PATH"
echo "========================================"
echo ""

# -------------------------------------------------------
# MACHINE 1 — web-01
# Healthy production server
# Mostly 200s, occasional 404s, rare errors
# IPs: 10.0.1.x (normal users browsing)
# -------------------------------------------------------
echo "[web-01] Healthy production traffic..."

HEALTHY_URLS=(
    "/test/200" "/test/200" "/test/200" "/test/200" "/test/200"
    "/test/200" "/test/200" "/test/201"
    "/test/301"
    "/test/404"
)

for i in $(jot -r 40 0 4); do
    IP="${WEB01_IPS[$i % ${#WEB01_IPS[@]}]}"
    URL="${HEALTHY_URLS[$RANDOM % ${#HEALTHY_URLS[@]}]}"
    req "$IP" "GET" "$URL"
done

echo "    done — 40 healthy requests from 10.0.1.x"
sleep 0.5

# -------------------------------------------------------
# MACHINE 2 — web-02
# Under brute force / credential stuffing attack
# One attacker IP hammering 401s
# IPs: 10.0.2.99 (attacker), few legit users
# -------------------------------------------------------
echo "[web-02] Brute force attack in progress..."

# Attacker hammering auth
for i in $(seq 1 30); do
    req "$WEB02_ATTACKER" "POST" "/test/401"
done

# A couple of legit users mixed in
for i in $(seq 1 5); do
    IP=$(random_from "${WEB02_IPS[@]:1}")
    req "$IP" "GET" "/test/200"
done

# Attacker switches to trying different paths
for i in $(seq 1 10); do
    req "$WEB02_ATTACKER" "POST" "/test/403"
done

echo "    done — 45 requests, 40 from attacker 10.0.2.99"
sleep 0.5

# -------------------------------------------------------
# MACHINE 3 — web-03
# Server having backend issues
# High rate of 500/502/503/504
# IPs: 10.0.3.x (internal users hitting broken service)
# -------------------------------------------------------
echo "[web-03] Server errors — backend instability..."

SERVER_ERROR_URLS=("/test/500" "/test/502" "/test/503" "/test/504")

for i in $(seq 1 25); do
    IP=$(random_from "${WEB03_IPS[@]}")
    URL="${SERVER_ERROR_URLS[$RANDOM % ${#SERVER_ERROR_URLS[@]}]}"
    req "$IP" "GET" "$URL"
done

# Some normal requests showing the server is partially up
for i in $(seq 1 5); do
    IP=$(random_from "${WEB03_IPS[@]}")
    req "$IP" "GET" "/test/200"
done

echo "    done — 30 requests, 25 server errors from 10.0.3.x"
sleep 0.5

# -------------------------------------------------------
# MACHINE 4 — web-04
# Active port scan / path probing
# Scanner methodically hitting known vulnerable paths
# IPs: 10.0.4.55 (scanner)
# -------------------------------------------------------
echo "[web-04] Path scanning / probing..."

PROBE_PATHS=(
    "/.env"
    "/wp-login.php"
    "/wp-admin"
    "/phpmyadmin"
    "/admin"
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
    "/.DS_Store"
    "/server-status"
    "/debug"
    "/test/403"
    "/test/404"
)

# Scanner hits all probe paths
for path in "${PROBE_PATHS[@]}"; do
    req "$WEB04_SCANNER" "GET" "$path"
done

# Second scanner joins in
for path in "${PROBE_PATHS[@]:0:10}"; do
    req "10.0.4.56" "GET" "$path"
done

echo "    done — ${#PROBE_PATHS[@]} probe paths from 10.0.4.55 + 10 from 10.0.4.56"
sleep 0.5

# -------------------------------------------------------
# MACHINE 5 — web-05
# DDoS flood
# High volume from many IPs simultaneously
# IPs: 192.168.11.30-40 (botnet simulation)
# -------------------------------------------------------
echo "[web-05] DDoS flood from botnet..."

# Flood of GET requests from all IPs
for i in $(jot -r 60 0 10); do
    IP="${WEB05_IPS[$i % ${#WEB05_IPS[@]}]}"
    req "$IP" "GET" "/test/200"
done

# Rate limiting kicks in
for i in $(jot -r 20 0 10); do
    IP="${WEB05_IPS[$i % ${#WEB05_IPS[@]}]}"
    req "$IP" "GET" "/test/429"
done

# Some POST flood too
for i in $(jot -r 10 0 10); do
    IP="${WEB05_IPS[$i % ${#WEB05_IPS[@]}]}"
    req "$IP" "POST" "/test/429"
done

echo "    done — 90 flood requests from 192.168.11.30-40"

# -------------------------------------------------------
# DONE
# -------------------------------------------------------
echo ""
echo "========================================"
echo "  All machines simulated"
echo ""
echo "  web-01  10.0.1.x     healthy traffic"
echo "  web-02  10.0.2.99    brute force attacker"
echo "  web-03  10.0.3.x     server errors"
echo "  web-04  10.0.4.55    path scanner"
echo "  web-05  192.168.11.x DDoS botnet"
echo ""
echo "  Check dashboard: http://localhost:5173"
echo "========================================"
echo ""

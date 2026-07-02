#!/bin/bash

# -------------------------------------------------------
# generate_external.sh
# Simulates requests from external (non-private) IPs
# by adding them as loopback aliases then curling from them.
#
# Usage: sudo ./generate_external.sh [HOST]
# Must be run with sudo to add network interfaces.
# -------------------------------------------------------

HOST="${1:-http://localhost:80}"

# -------------------------------------------------------
# External IPs to simulate (RFC 5737 test ranges —
# safe to use, won't route to real internet)
# -------------------------------------------------------
EXTERNAL_IPS=(
    "203.0.113.1"
    "203.0.113.2"
    "203.0.113.3"
    "203.0.113.4"
    "203.0.113.5"
    "198.51.100.1"
    "198.51.100.2"
    "198.51.100.3"
    "198.51.100.4"
    "198.51.100.5"
    "45.33.32.10"
    "45.33.32.11"
    "45.33.32.12"
    "78.46.90.20"
    "78.46.90.21"
)

# Single external attacker IP
EXT_ATTACKER="203.0.113.99"

random_ext_ip() {
    echo "${EXTERNAL_IPS[$RANDOM % ${#EXTERNAL_IPS[@]}]}"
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
echo "  External IP Log Generator"
echo "  Target: $HOST"
echo "========================================"
echo ""

# -------------------------------------------------------
# Step 1 — Add external IPs as loopback aliases
# -------------------------------------------------------
echo "[setup] Adding external IPs as loopback aliases..."
echo "        (requires sudo)"

for IP in "${EXTERNAL_IPS[@]}" "$EXT_ATTACKER"; do
    sudo ifconfig lo0 alias "$IP" 2>/dev/null && echo "    + $IP" || echo "    ! failed: $IP"
done
echo ""

# -------------------------------------------------------
# Scenario A — Normal external browsing traffic
# -------------------------------------------------------
echo "[A] Normal external traffic..."

NORMAL_URLS=("/test/200" "/test/200" "/test/200" "/test/201" "/test/301" "/test/404")

for i in $(jot -r 100000 14); do
    IP="${EXTERNAL_IPS[$i % ${#EXTERNAL_IPS[@]}]}"
    URL="${NORMAL_URLS[$RANDOM % ${#NORMAL_URLS[@]}]}"
    req "$IP" "GET" "$URL"
done

echo "    done — 20 normal external requests"
sleep 0.5

# -------------------------------------------------------
# Scenario B — External brute force attack
# Single external IP hammering auth
# -------------------------------------------------------
echo "[B] External brute force from $EXT_ATTACKER..."

for i in $(seq 1 25); do
    req "$EXT_ATTACKER" "POST" "/test/401"
done

for i in $(seq 1 10); do
    req "$EXT_ATTACKER" "POST" "/test/403"
done

echo "    done — 35 brute force attempts from $EXT_ATTACKER"
sleep 0.5

# -------------------------------------------------------
# Scenario C — External path scanning
# -------------------------------------------------------
echo "[C] External path scanning..."

PROBE_PATHS=(
    "/.env" "/wp-login.php" "/wp-admin" "/phpmyadmin"
    "/admin" "/.git/config" "/config.php" "/backup.sql"
    "/.htaccess" "/shell.php" "/xmlrpc.php" "/console"
    "/actuator/env" "/.DS_Store" "/server-status"
)

for path in "${PROBE_PATHS[@]}"; do
    req "203.0.113.1" "GET" "$path"
done

for path in "${PROBE_PATHS[@]:0:8}"; do
    req "198.51.100.1" "GET" "$path"
done

echo "    done — ${#PROBE_PATHS[@]} paths probed from external IPs"
sleep 0.5

# -------------------------------------------------------
# Scenario D — External DDoS flood
# -------------------------------------------------------
echo "[D] External DDoS flood..."

for i in $(jot -r 40 0 14); do
    IP="${EXTERNAL_IPS[$i % ${#EXTERNAL_IPS[@]}]}"
    req "$IP" "GET" "/test/429"
done

echo "    done — 40 flood requests from external IPs"
sleep 0.5

# -------------------------------------------------------
# Scenario E — Mixed external traffic with server errors
# -------------------------------------------------------
echo "[E] External requests hitting server errors..."

SERVER_ERROR_URLS=("/test/500" "/test/502" "/test/503" "/test/504")

for i in $(seq 1 15); do
    IP=$(random_ext_ip)
    URL="${SERVER_ERROR_URLS[$RANDOM % ${#SERVER_ERROR_URLS[@]}]}"
    req "$IP" "GET" "$URL"
done

echo "    done — 15 server errors from external IPs"

# -------------------------------------------------------
# Done
# -------------------------------------------------------
echo ""
echo "========================================"
echo "  External scenarios complete"
echo ""
echo "  External IPs used:"
for IP in "${EXTERNAL_IPS[@]}" "$EXT_ATTACKER"; do
    echo "    $IP"
done
echo ""
echo "  Check dashboard: http://localhost:5173"
echo "  These will show as EXTERNAL in the dashboard"
echo "========================================"
echo ""

# -------------------------------------------------------
# Optional cleanup — remove loopback aliases after
# Uncomment if you want to clean up after running
# -------------------------------------------------------
# echo "[cleanup] Removing loopback aliases..."
# for IP in "${EXTERNAL_IPS[@]}" "$EXT_ATTACKER"; do
#     sudo ifconfig lo0 -alias "$IP" 2>/dev/null
# done

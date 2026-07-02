#!/bin/bash

# -------------------------------------------------------
# generate_logs.sh
# Runs all traffic scenarios in a loop for 10 minutes.
# Covers local + external IPs, all error codes.
#
# Usage: sudo ./generate_logs.sh [HOST]
# -------------------------------------------------------

HOST="${1:-http://localhost:80}"
DURATION=600  # 10 minutes

LOCAL_IPS=(
    "10.0.1.10" "10.0.1.11" "10.0.1.12" "10.0.1.13" "10.0.1.14"
    "10.0.2.99" "10.0.2.100"
    "10.0.3.20" "10.0.3.21" "10.0.3.22"
    "10.0.4.55" "10.0.4.56"
    "172.16.0.5" "172.16.0.9" "172.16.8.100"
    "192.168.11.30" "192.168.11.31" "192.168.11.32"
    "192.168.11.33" "192.168.11.34" "192.168.11.35"
    "192.168.11.36" "192.168.11.37" "192.168.11.38"
    "192.168.11.39" "192.168.11.40"
)

EXTERNAL_IPS=(
    "203.0.113.1"  "203.0.113.2"  "203.0.113.3"
    "203.0.113.4"  "203.0.113.5"  "203.0.113.99"
    "198.51.100.1" "198.51.100.2" "198.51.100.3"
    "198.51.100.4" "198.51.100.5"
    "45.33.32.10"  "45.33.32.11"  "45.33.32.12"
    "78.46.90.20"  "78.46.90.21"
)

ALL_IPS=("${LOCAL_IPS[@]}" "${EXTERNAL_IPS[@]}")

LOCAL_ATTACKER="10.0.2.99"
EXT_ATTACKER="203.0.113.99"
LOCAL_SCANNER="10.0.4.55"
EXT_SCANNER="198.51.100.1"

PROBE_PATHS=(
    "/.env" "/wp-login.php" "/wp-admin" "/phpmyadmin"
    "/admin" "/admin/login" "/.git/config" "/config.php"
    "/backup.sql" "/.htaccess" "/shell.php" "/xmlrpc.php"
    "/actuator/env" "/.DS_Store" "/server-status" "/debug"
    "/test/403" "/test/404"
)

NORMAL_URLS=("/test/200" "/test/200" "/test/200" "/test/201" "/test/301" "/test/404")
SERVER_ERROR_URLS=("/test/500" "/test/502" "/test/503" "/test/504")

rand_local()    { echo "${LOCAL_IPS[$RANDOM % ${#LOCAL_IPS[@]}]}"; }
rand_external() { echo "${EXTERNAL_IPS[$RANDOM % ${#EXTERNAL_IPS[@]}]}"; }
rand_any()      { echo "${ALL_IPS[$RANDOM % ${#ALL_IPS[@]}]}"; }

req() {
    curl --interface "$1" -X "$2" -u user1:Welcome1 \
         -s -o /dev/null --max-time 5 "$HOST$3"
}

# -------------------------------------------------------
# Setup
# -------------------------------------------------------
echo ""
echo "========================================"
echo "  Log Generator — running for 10 minutes"
echo "  Target: $HOST"
echo "========================================"
echo ""
echo "[setup] Adding loopback aliases..."
for IP in "${LOCAL_IPS[@]}" "${EXTERNAL_IPS[@]}"; do
    sudo ifconfig lo0 alias "$IP" 2>/dev/null
done
echo "    done"
echo ""

# -------------------------------------------------------
# Main loop — runs every scenario repeatedly for 10 mins
# -------------------------------------------------------
START=$(date +%s)
RUN=0

while true; do
    ELAPSED=$(( $(date +%s) - START ))
    [ "$ELAPSED" -ge "$DURATION" ] && break

    RUN=$((RUN + 1))
    REMAINING=$(( DURATION - ELAPSED ))
    echo "--- Run #$RUN | ${ELAPSED}s elapsed | ${REMAINING}s remaining ---"

    # 1. Healthy traffic — local + external
    for i in $(jot -r 15 0 25); do
        req "${LOCAL_IPS[$i % ${#LOCAL_IPS[@]}]}" "GET" "${NORMAL_URLS[$RANDOM % ${#NORMAL_URLS[@]}]}"
    done
    for i in $(jot -r 10 0 15); do
        req "${EXTERNAL_IPS[$i % ${#EXTERNAL_IPS[@]}]}" "GET" "${NORMAL_URLS[$RANDOM % ${#NORMAL_URLS[@]}]}"
    done

    # 2. Local brute force
    for i in $(seq 1 10); do req "$LOCAL_ATTACKER" "POST" "/test/401"; done
    for i in $(seq 1 5);  do req "$LOCAL_ATTACKER" "POST" "/test/403"; done

    # 3. External brute force
    for i in $(seq 1 10); do req "$EXT_ATTACKER" "POST" "/test/401"; done
    for i in $(seq 1 5);  do req "$EXT_ATTACKER" "POST" "/test/403"; done

    # 4. Local path scanning
    for path in "${PROBE_PATHS[@]}"; do req "$LOCAL_SCANNER" "GET" "$path"; done

    # 5. External path scanning
    for path in "${PROBE_PATHS[@]}"; do req "$EXT_SCANNER" "GET" "$path"; done

    # 6. Server errors — mixed IPs
    for i in $(seq 1 10); do
        req "$(rand_any)" "GET" "${SERVER_ERROR_URLS[$RANDOM % ${#SERVER_ERROR_URLS[@]}]}"
    done

    # 7. Rate limiting — local + external burst
    for i in $(seq 1 10); do req "$(rand_local)"    "GET" "/test/429"; done
    for i in $(seq 1 10); do req "$(rand_external)" "GET" "/test/429"; done
    for i in $(seq 1 10); do req "$LOCAL_ATTACKER"  "GET" "/test/429"; done

    # 8. Local DDoS
    for i in $(jot -r 20 0 25); do
        req "${LOCAL_IPS[$i % ${#LOCAL_IPS[@]}]}" "GET" "/test/200"
    done

    # 9. External DDoS
    for i in $(jot -r 20 0 15); do
        req "${EXTERNAL_IPS[$i % ${#EXTERNAL_IPS[@]}]}" "GET" "/test/200"
    done

    # 10. Random mixed — totally random IP + code each time
    for i in $(seq 1 10); do
        req "$(rand_any)" "GET" "${NORMAL_URLS[$RANDOM % ${#NORMAL_URLS[@]}]}"
    done

done

echo ""
echo "========================================"
echo "  Done — $RUN runs completed in 10 minutes"
echo "  Check dashboard: http://localhost:5173"
echo "========================================"
echo ""

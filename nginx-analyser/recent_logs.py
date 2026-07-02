from datetime import datetime, timedelta
import re

LOG_FILE = "/opt/homebrew/var/log/nginx/access.log"

# Time window (30 minutes)
TIME_WINDOW_MINUTES = 30
MAX_ENTRIES = 100

# Regex to extract timestamp
timestamp_pattern = re.compile(r"\[(.*?)\]")

def parse_timestamp(log_line):
    match = timestamp_pattern.search(log_line)
    if match:
        time_str = match.group(1)
        return datetime.strptime(time_str, "%d/%b/%Y:%H:%M:%S %z")
    return None

def get_recent_logs():
    now = datetime.now().astimezone()
    cutoff_time = now - timedelta(minutes=TIME_WINDOW_MINUTES)

    recent_entries = []

    with open(LOG_FILE, "r") as f:
        lines = f.readlines()

    # Iterate from bottom (most recent first)
    for line in reversed(lines):
        log_time = parse_timestamp(line)

        if log_time and log_time >= cutoff_time:
            recent_entries.append(line)
        elif log_time and log_time < cutoff_time:
            break  # older than 30 mins, stop scanning

        if len(recent_entries) >= MAX_ENTRIES:
            break

    return list(reversed(recent_entries))


if __name__ == "__main__":
    logs = get_recent_logs()
    print(f"Found {len(logs)} entries from last 30 minutes:\n")

    for log in logs:
        print(log.strip())

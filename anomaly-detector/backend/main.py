from fastapi import FastAPI, UploadFile, File, Query
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import StreamingResponse
from pydantic import BaseModel
import re
import json
import httpx
import asyncio
import threading
import time
from datetime import datetime
from collections import defaultdict
from typing import Optional
import os

app = FastAPI()

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

# In-memory log store
log_entries = []

# Live tail state
tail_path = None
tail_active = False
tail_thread = None

# SSE subscribers
subscribers: list = []

# -------------------------------------------------------
# Log parsing
# -------------------------------------------------------
LOG_PATTERN = re.compile(
    r'(?P<ip>\S+)\s+'           # remote_addr
    r'(?P<forwarded>\S+)\s+'    # - or x_forwarded_for
    r'(?P<user>\S+)\s+'         # remote_user
    r'\[(?P<time>[^\]]+)\]\s+'  # time_local
    r'"(?P<request>[^"]+)"\s+'  # request
    r'(?P<status>\d{3})\s+'     # status
    r'(?P<bytes>\d+)'           # body_bytes_sent
)

def parse_line(line: str) -> Optional[dict]:
    m = LOG_PATTERN.match(line.strip())
    if not m:
        return None
    d = m.groupdict()
    try:
        dt = datetime.strptime(d["time"], "%d/%b/%Y:%H:%M:%S %z")
    except:
        return None
    parts = d["request"].split()
    return {
        "ip": d["ip"],
        "forwarded": d["forwarded"],
        "user": d["user"],
        "time": dt.isoformat(),
        "timestamp": dt.timestamp(),
        "method": parts[0] if len(parts) > 0 else "-",
        "path": parts[1] if len(parts) > 1 else "-",
        "status": int(d["status"]),
        "bytes": int(d["bytes"]),
    }

# -------------------------------------------------------
# Background tail thread
# Watches the log file for new lines and pushes to SSE
# -------------------------------------------------------
def tail_file(path: str):
    global log_entries, tail_active
    with open(path, "r", errors="ignore") as f:
        f.seek(0, 2)  # seek to end — only watch NEW lines
        while tail_active:
            line = f.readline()
            if line:
                entry = parse_line(line)
                if entry:
                    log_entries.append(entry)
                    for q in subscribers:
                        try:
                            q.put_nowait(entry)
                        except:
                            pass
            else:
                time.sleep(0.5)

def is_local_ip(ip: str) -> bool:
    """Returns True if IP is in a private/local range"""
    try:
        parts = ip.split(".")
        if len(parts) != 4:
            return False
        first = int(parts[0])
        second = int(parts[1])
        return (
            first == 10 or                        # 10.0.0.0/8
            first == 127 or                       # 127.0.0.0/8
            (first == 172 and 16 <= second <= 31) or  # 172.16.0.0/12
            (first == 192 and second == 168)      # 192.168.0.0/16
        )
    except:
        return False


# -------------------------------------------------------
# Endpoints
# -------------------------------------------------------

@app.post("/upload")
async def upload_log(file: UploadFile = File(...)):
    global log_entries
    content = await file.read()
    lines = content.decode("utf-8", errors="ignore").splitlines()
    log_entries = [e for e in (parse_line(l) for l in lines) if e]
    return {"parsed": len(log_entries)}


@app.post("/load")
async def load_log(path: str = Query(...)):
    global log_entries
    if not os.path.exists(path):
        return {"error": "File not found"}
    with open(path, "r", errors="ignore") as f:
        lines = f.readlines()
    log_entries = [e for e in (parse_line(l) for l in lines) if e]
    return {"parsed": len(log_entries)}


@app.post("/tail/start")
async def start_tail(path: str = Query(...)):
    global tail_path, tail_active, tail_thread, log_entries
    if not os.path.exists(path):
        return {"error": "File not found"}

    # stop existing tail
    tail_active = False
    if tail_thread and tail_thread.is_alive():
        tail_thread.join(timeout=2)

    # load all existing lines first
    with open(path, "r", errors="ignore") as f:
        lines = f.readlines()
    log_entries = [e for e in (parse_line(l) for l in lines) if e]

    # start watching for new lines
    tail_path = path
    tail_active = True
    tail_thread = threading.Thread(target=tail_file, args=(path,), daemon=True)
    tail_thread.start()

    return {"status": "tailing", "path": path, "existing_entries": len(log_entries)}


@app.post("/tail/stop")
async def stop_tail():
    global tail_active
    tail_active = False
    return {"status": "stopped"}


@app.get("/tail/status")
async def tail_status():
    return {
        "active": tail_active,
        "path": tail_path,
        "total_entries": len(log_entries)
    }


@app.get("/stream")
async def stream_events():
    """SSE — pushes each new log entry to the frontend in real time"""
    queue = asyncio.Queue()
    subscribers.append(queue)

    async def event_generator():
        try:
            while True:
                try:
                    entry = await asyncio.wait_for(queue.get(), timeout=15)
                    yield f"data: {json.dumps(entry)}\n\n"
                except asyncio.TimeoutError:
                    yield ": keepalive\n\n"
        finally:
            if queue in subscribers:
                subscribers.remove(queue)

    return StreamingResponse(event_generator(), media_type="text/event-stream", headers={
        "Cache-Control": "no-cache",
        "X-Accel-Buffering": "no",
    })


def filter_by_window(entries, minutes: int):
    if not entries:
        return []
    cutoff = datetime.now().astimezone().timestamp() - (minutes * 60)
    filtered = [e for e in entries if e["timestamp"] >= cutoff]
    return filtered if filtered else entries


@app.get("/summary")
def get_summary(window: int = 60):
    entries = filter_by_window(log_entries, window)
    if not entries:
        return {"error": "No log entries loaded"}

    status_counts = defaultdict(int)
    ip_counts = defaultdict(int)
    path_counts = defaultdict(int)
    errors_by_ip = defaultdict(int)

    local_count = 0
    external_count = 0
    local_ips = set()
    external_ips = set()

    for e in entries:
        status_counts[str(e["status"])] += 1
        ip_counts[e["ip"]] += 1
        path_counts[e["path"]] += 1
        if e["status"] >= 400:
            errors_by_ip[e["ip"]] += 1
        if is_local_ip(e["ip"]):
            local_count += 1
            local_ips.add(e["ip"])
        else:
            external_count += 1
            external_ips.add(e["ip"])

    top_ips_with_locality = [
        {"ip": ip, "count": count, "local": is_local_ip(ip)}
        for ip, count in sorted(ip_counts.items(), key=lambda x: -x[1])[:10]
    ]

    return {
        "total": len(entries),
        "window_minutes": window,
        "status_counts": dict(status_counts),
        "top_ips": sorted(ip_counts.items(), key=lambda x: -x[1])[:10],
        "top_ips_detail": top_ips_with_locality,
        "top_paths": sorted(path_counts.items(), key=lambda x: -x[1])[:10],
        "errors_by_ip": sorted(errors_by_ip.items(), key=lambda x: -x[1])[:10],
        "local_requests": local_count,
        "external_requests": external_count,
        "local_ip_count": len(local_ips),
        "external_ip_count": len(external_ips),
    }




@app.get("/timeseries")
def get_timeseries(window: int = 60):
    entries = filter_by_window(log_entries, window)
    if not entries:
        return {"status_series": [], "ip_series": [], "top_ips": []}

    if window <= 15:
        bucket_secs = 60
    elif window <= 60:
        bucket_secs = 300
    elif window <= 120:
        bucket_secs = 600
    else:
        bucket_secs = 3600

    time_buckets = defaultdict(lambda: defaultdict(int))
    ip_buckets = defaultdict(lambda: defaultdict(int))
    ip_counts = defaultdict(int)
    for e in entries:
        ip_counts[e["ip"]] += 1
    top_ips = [ip for ip, _ in sorted(ip_counts.items(), key=lambda x: -x[1])[:5]]

    for e in entries:
        bucket = int(e["timestamp"] // bucket_secs) * bucket_secs
        status_class = f"{str(e['status'])[0]}xx"
        time_buckets[bucket][status_class] += 1
        if e["ip"] in top_ips:
            ip_buckets[bucket][e["ip"]] += 1

    min_bucket = min(time_buckets.keys())
    max_bucket = max(time_buckets.keys())
    all_buckets = range(int(min_bucket), int(max_bucket) + bucket_secs, bucket_secs)

    status_series = []
    ip_series = []
    for b in all_buckets:
        label = datetime.fromtimestamp(b).strftime("%H:%M")
        row = {"time": label}
        row.update(time_buckets.get(b, {}))
        status_series.append(row)
        ip_row = {"time": label}
        ip_row.update(ip_buckets.get(b, {}))
        ip_series.append(ip_row)

    return {"status_series": status_series, "ip_series": ip_series, "top_ips": top_ips}
@app.get("/anomalies")
def get_anomalies(window: int = 60):
    entries = filter_by_window(log_entries, window)
    if not entries:
        return {"anomalies": []}

    anomalies = []

    ip_total = defaultdict(int)
    ip_errors = defaultdict(int)
    for e in entries:
        ip_total[e["ip"]] += 1
        if e["status"] >= 400:
            ip_errors[e["ip"]] += 1

    for ip, total in ip_total.items():
        errors = ip_errors[ip]
        rate = errors / total
        if total >= 5 and rate >= 0.5:
            anomalies.append({
                "type": "high_error_rate",
                "ip": ip,
                "local": is_local_ip(ip),
                "detail": f"{errors}/{total} requests were errors ({rate:.0%})",
                "severity": "high" if rate >= 0.8 else "medium"
            })

    avg_requests = sum(ip_total.values()) / len(ip_total)
    for ip, total in ip_total.items():
        if total > max(10, avg_requests * 3):
            anomalies.append({
                "type": "request_spike",
                "ip": ip,
                "local": is_local_ip(ip),
                "detail": f"{total} requests (avg is {avg_requests:.1f})",
                "severity": "medium"
            })

    ip_401 = defaultdict(int)
    for e in entries:
        if e["status"] == 401:
            ip_401[e["ip"]] += 1
    for ip, count in ip_401.items():
        if count >= 3:
            anomalies.append({
                "type": "auth_brute_force",
                "ip": ip,
                "local": is_local_ip(ip),
                "detail": f"{count} failed auth attempts",
                "severity": "high"
            })

    suspicious = [".env", "wp-login", "phpmyadmin", "admin", ".git", "passwd"]
    path_hits = defaultdict(lambda: defaultdict(int))
    for e in entries:
        for s in suspicious:
            if s in e["path"]:
                path_hits[s][e["ip"]] += 1
    for pattern, ips in path_hits.items():
        for ip, count in ips.items():
            anomalies.append({
                "type": "suspicious_path",
                "ip": ip,
                "local": is_local_ip(ip),
                "detail": f"Probing '{pattern}' ({count} times)",
                "severity": "medium"
            })

    total_5xx = sum(1 for e in entries if e["status"] >= 500)
    if len(entries) > 0 and total_5xx / len(entries) > 0.1:
        anomalies.append({
            "type": "server_error_spike",
            "ip": "server-wide",
            "detail": f"{total_5xx} 5xx errors ({total_5xx/len(entries):.0%} of traffic)",
            "severity": "high"
        })

    return {"anomalies": anomalies, "total_entries_analyzed": len(entries)}


class ChatRequest(BaseModel):
    question: str
    window: int = 60


@app.post("/chat")
async def chat(req: ChatRequest):
    entries = filter_by_window(log_entries, req.window)
    summary = get_summary(req.window)
    anomalies = get_anomalies(req.window)

    context = f"""
You are an expert nginx log analyst. Answer the user's question based on the log data below.

TIME WINDOW: Last {req.window} minutes
TOTAL REQUESTS: {summary.get('total', 0)}
STATUS CODE BREAKDOWN: {json.dumps(summary.get('status_counts', {}))}
TOP IPs: {json.dumps(summary.get('top_ips', []))}
TOP PATHS: {json.dumps(summary.get('top_paths', []))}
ERRORS BY IP: {json.dumps(summary.get('errors_by_ip', []))}
ANOMALIES DETECTED: {json.dumps(anomalies.get('anomalies', []))}

Sample log entries (up to 20):
{json.dumps(entries[:20], indent=2)}

User question: {req.question}

Give a concise, specific answer based on the data. If you spot security concerns, mention them.
"""

    async def stream():
        async with httpx.AsyncClient(timeout=60) as client:
            async with client.stream("POST", "http://localhost:11434/api/generate", json={
                "model": "llama3",
                "prompt": context,
                "stream": True
            }) as response:
                async for line in response.aiter_lines():
                    if line:
                        try:
                            data = json.loads(line)
                            if "response" in data:
                                yield data["response"]
                        except:
                            pass

    return StreamingResponse(stream(), media_type="text/plain")

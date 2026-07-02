import requests

LOG_FILE = "/opt/homebrew/var/log/nginx/access.log"

with open(LOG_FILE, "r") as f:
    logs = f.readlines()[-20:]

log_text = "".join(logs)

prompt = f"""
You are a cybersecurity log analysis assistant.

Analyze the following Nginx logs.
Identify:
- Errors (4xx, 5xx)
- Suspicious patterns
- Repeated failures
- Anything unusual

Logs:
{log_text}
"""

response = requests.post(
    "http://localhost:11434/api/generate",
    json={
        "model": "llama3",
        "prompt": prompt,
        "stream": False
    }
)

print(response.json()["response"])

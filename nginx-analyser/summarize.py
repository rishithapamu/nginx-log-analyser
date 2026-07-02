import requests

LOG_FILE = "/opt/homebrew/var/log/nginx/access.log"
MODEL = "llama3"

def get_recent_logs(n=50):
    with open(LOG_FILE, "r") as f:
        lines = f.readlines()
    return "".join(lines[-n:])

def summarize_logs(log_text):
    prompt = f"""
You are an expert cybersecurity log analyst.

Analyze the following Nginx access logs and provide:

1. Summary of activity
2. Count and explanation of 4xx errors
3. Count and explanation of 5xx errors
4. Any suspicious IP addresses
5. Any repeated patterns
6. Whether this looks malicious or normal testing

Logs:
{log_text}

Provide a structured analysis.
"""

    response = requests.post(
        "http://localhost:11434/api/generate",
        json={
            "model": MODEL,
            "prompt": prompt,
            "stream": False
        }
    )

    return response.json()["response"]

if __name__ == "__main__":
    logs = get_recent_logs(50)
    analysis = summarize_logs(logs)
    print("\n--- AI Log Summary ---\n")
    print(analysis)

import requests
import numpy as np

# -------- CONFIG --------
LOG_FILE = "/opt/homebrew/var/log/nginx/access.log"
EMBED_MODEL = "nomic-embed-text"
LLM_MODEL = "llama3"
CHUNK_SIZE = 10  # lines per chunk
# ------------------------

# Create embedding using Ollama
def get_embedding(text):
    response = requests.post(
        "http://localhost:11434/api/embeddings",
        json={
            "model": "nomic-embed-text",
            "input": text
        }
    )

    data = response.json()

    print("FULL OLLAMA RESPONSE:")
    print(data)

    if "embedding" not in data:
        raise Exception("Embedding failed. See response above.")

    return np.array(data["embedding"])

# Load logs and split into chunks
def load_log_chunks():
    with open(LOG_FILE, "r") as f:
        lines = f.readlines()

    chunks = []
    for i in range(0, len(lines), CHUNK_SIZE):
        chunk = "".join(lines[i:i+CHUNK_SIZE])
        chunks.append(chunk)

    return chunks


# Cosine similarity
def cosine_similarity(a, b):
    return np.dot(a, b) / (np.linalg.norm(a) * np.linalg.norm(b))


# Build vector store
def build_vector_store(chunks):
    embeddings = []
    for chunk in chunks:
        emb = get_embedding(chunk)
        embeddings.append(emb)
    return embeddings


# Retrieve most relevant logs
def retrieve_relevant_chunks(question, chunks, embeddings, top_k=3):
    question_embedding = get_embedding(question)

    scores = []
    for i, emb in enumerate(embeddings):
        score = cosine_similarity(question_embedding, emb)
        scores.append((score, i))

    scores.sort(reverse=True)
    top_chunks = [chunks[i] for _, i in scores[:top_k]]

    return "\n".join(top_chunks)


# Ask Llama to analyze
def ask_llama(context, question):
    prompt = f"""
You are an expert cybersecurity log analyst.

Using ONLY the logs below, answer the question.

Logs:
{context}

Question:
{question}

Provide a clear explanation.
"""

    response = requests.post(
        "http://localhost:11434/api/generate",
        json={
            "model": LLM_MODEL,
            "prompt": prompt,
            "stream": False
        }
    )

    return response.json()["response"]


# -------- MAIN --------
print("Loading logs...")
chunks = load_log_chunks()

print("Creating embeddings (this may take a moment)...")
embeddings = build_vector_store(chunks)

print("Ready! Ask a question about your logs.")
question = input("Your question: ")

context = retrieve_relevant_chunks(question, chunks, embeddings)

answer = ask_llama(context, question)

print("\n--- AI Analysis ---\n")
print(answer)

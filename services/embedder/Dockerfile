# Build context must be the repo root so we can COPY proto/ files.
# docker compose sets: build: { context: .., dockerfile: services/embedder/Dockerfile }

FROM python:3.14-slim AS proto-gen

RUN pip install --no-cache-dir grpcio-tools protobuf

WORKDIR /workspace
# Copy only the embed proto; the stubs generator only needs this file.
COPY proto/papercrawler/v1/embed.proto ./embed.proto
RUN mkdir -p /gen && \
    python -m grpc_tools.protoc \
    -I . \
    --python_out=/gen \
    --grpc_python_out=/gen \
    embed.proto

# ── Runtime image ─────────────────────────────────────────────────────────────
FROM python:3.14-slim

# Install PyTorch CPU-only first (large layer, cached separately).
RUN pip install --no-cache-dir torch --index-url https://download.pytorch.org/whl/cpu

COPY services/embedder/requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

# Pre-download the model so the container starts without internet access.
RUN python -c "from sentence_transformers import SentenceTransformer; SentenceTransformer('all-MiniLM-L6-v2')"

WORKDIR /app

# Place generated stubs where server.py can find them.
COPY --from=proto-gen /gen/ ./gen/

COPY services/embedder/server.py .

EXPOSE 50051

CMD ["python", "server.py"]

# Build context must be repo root.
# docker compose sets: build: { context: .., dockerfile: services/acl-crawler/Dockerfile }

FROM python:3.14-slim AS proto-gen

RUN pip install --no-cache-dir grpcio-tools protobuf

WORKDIR /workspace
COPY proto/papercrawler/v1/acl.proto ./acl.proto
RUN mkdir -p /gen && \
    python -m grpc_tools.protoc \
    -I . \
    --python_out=/gen \
    --grpc_python_out=/gen \
    acl.proto

# ── Runtime image ─────────────────────────────────────────────────────────────
FROM python:3.14-slim

RUN apt-get update && apt-get install -y --no-install-recommends git && \
    rm -rf /var/lib/apt/lists/*

COPY services/acl-crawler/requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

WORKDIR /app

COPY --from=proto-gen /gen/ ./gen/
COPY services/acl-crawler/server.py .

VOLUME ["/root/.acl-anthology"]
EXPOSE 50052

CMD ["python", "server.py"]

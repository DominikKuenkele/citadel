# Build context must be the repo root.
# docker compose sets: build: { context: .., dockerfile: frontend/Dockerfile }

FROM node:lts-alpine AS builder

WORKDIR /app

COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci

COPY frontend/ ./

# .env is written by CI before the build; honour it if present.
RUN npm run build

# ── Runtime image ─────────────────────────────────────────────────────────────
FROM nginx:alpine

COPY --from=builder /app/dist /usr/share/nginx/html

# Single-page app: fall back to index.html for all routes.
COPY frontend/nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]

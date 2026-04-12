#!/bin/sh
set -e

DATABASE_URL="postgres://${DB_USER}:${DB_PASSWORD}@${DB_HOST}:${DB_PORT}/${DB_NAME}?sslmode=disable"

echo "Running database migrations..."
dbmate --url "$DATABASE_URL" --migrations-dir /app/db/migrations up

echo "Starting air (hot-reload + Delve on :2345)..."
exec air

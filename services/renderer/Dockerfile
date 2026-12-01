FROM python:3.15-slim@sha256:08a4c22c92b79ec821a7ad49768480039ee5b7accac3955228e75366e30abc8e

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

WORKDIR /app
COPY render.py server.py ./
COPY test_render.py ./
COPY fixtures fixtures
RUN python -m unittest test_render && rm -r test_render.py fixtures

EXPOSE 8000
CMD ["python", "server.py"]

FROM python:3.15-slim@sha256:0f67aa500f18586fe4e9bb124c4431661e28e5254fddab76027fc8b8fc751b8a

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

WORKDIR /app
COPY render.py server.py ./
COPY test_render.py ./
COPY fixtures fixtures
RUN python -m unittest test_render && rm -r test_render.py fixtures

EXPOSE 8000
CMD ["python", "server.py"]

FROM python:3.15-slim@sha256:65a65fc7b30b06cb6df4930fd4650697cb23f4c2698ab81fc87e4b031bc36928

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

WORKDIR /app
COPY render.py server.py ./
COPY test_render.py ./
COPY fixtures fixtures
RUN python -m unittest test_render && rm -r test_render.py fixtures

EXPOSE 8000
CMD ["python", "server.py"]

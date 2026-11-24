FROM python:3.15-slim@sha256:63bb298d2b7b88f176f51b5189f54ce6535c997682ea70885d2132f5d473a8a5

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

WORKDIR /app
COPY render.py server.py ./
COPY test_render.py ./
COPY fixtures fixtures
RUN python -m unittest test_render && rm -r test_render.py fixtures

EXPOSE 8000
CMD ["python", "server.py"]

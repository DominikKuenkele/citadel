FROM python:3.15-slim@sha256:b70a7fb3e60ceaf202ec9643be7d05cfddd334840ec58c54cda64242d743e41d

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

WORKDIR /app
COPY render.py server.py ./
COPY test_render.py ./
COPY fixtures fixtures
RUN python -m unittest test_render && rm -r test_render.py fixtures

EXPOSE 8000
CMD ["python", "server.py"]

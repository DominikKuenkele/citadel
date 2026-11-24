FROM python:3.15-slim@sha256:63bb298d2b7b88f176f51b5189f54ce6535c997682ea70885d2132f5d473a8a5

# CPU-only PyTorch first: it is the largest layer and changes least.
RUN pip install --no-cache-dir torch==2.15.0 --index-url https://download.pytorch.org/whl/cpu
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

WORKDIR /app
COPY server.py download.py ./
RUN python download.py
ENV HF_HUB_OFFLINE=1

EXPOSE 8000
CMD ["python", "server.py"]

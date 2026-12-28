FROM python:3.15-slim@sha256:0f67aa500f18586fe4e9bb124c4431661e28e5254fddab76027fc8b8fc751b8a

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

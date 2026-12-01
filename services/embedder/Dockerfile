FROM python:3.15-slim@sha256:08a4c22c92b79ec821a7ad49768480039ee5b7accac3955228e75366e30abc8e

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

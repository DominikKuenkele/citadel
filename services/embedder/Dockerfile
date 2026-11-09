FROM python:3.15-slim@sha256:65a65fc7b30b06cb6df4930fd4650697cb23f4c2698ab81fc87e4b031bc36928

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

"""Embeds papers with SPECTER2: its base model plus the proximity adapter, which is trained
for paper-to-paper similarity, from title and abstract as the model card prescribes."""

import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer

BASE, BASE_REVISION = "allenai/specter2_base", "3447645e1def9117997203454fa4495937bfbd83"
ADAPTER, ADAPTER_REVISION = "allenai/specter2", "2081559630a80fc5851d8f798a05ba81e9468089"
# Stored with every vector, so vectors of different models are never compared.
MODEL = f"{ADAPTER}@{ADAPTER_REVISION[:12]}"
MODELS = os.environ.get("MODELS", "/models")


def load():
    import torch
    from adapters import AutoAdapterModel
    from transformers import AutoTokenizer

    tokenizer = AutoTokenizer.from_pretrained(f"{MODELS}/base")
    model = AutoAdapterModel.from_pretrained(f"{MODELS}/base")
    model.load_adapter(f"{MODELS}/adapter", load_as="proximity", set_active=True)
    model.eval()

    def embed(papers):
        texts = [p["title"] + tokenizer.sep_token + (p.get("abstract") or "") for p in papers]
        inputs = tokenizer(texts, padding=True, truncation=True, max_length=512, return_tensors="pt", return_token_type_ids=False)
        with torch.inference_mode():
            return model(**inputs).last_hidden_state[:, 0, :].tolist()

    return embed


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.reply(200, {"model": MODEL}) if self.path == "/health" else self.reply(404, {"error": "not found"})

    def do_POST(self):
        if self.path != "/embed":
            return self.reply(404, {"error": "not found"})
        papers = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["papers"]
        self.reply(200, {"model": MODEL, "vectors": embed(papers) if papers else []})

    def reply(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    embed = load()
    HTTPServer(("", int(os.environ.get("PORT", "8000"))), Handler).serve_forever()

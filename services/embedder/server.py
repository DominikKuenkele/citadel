"""Embeds papers with SPECTER2: its base model plus the proximity adapter, which is trained
for paper-to-paper similarity, from title and abstract as the model card prescribes. Search
queries get the ad-hoc query adapter, which places a short query among the papers' vectors."""

import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer

BASE, BASE_REVISION = "allenai/specter2_base", "3447645e1def9117997203454fa4495937bfbd83"
ADAPTER, ADAPTER_REVISION = "allenai/specter2", "2081559630a80fc5851d8f798a05ba81e9468089"
QUERY_ADAPTER, QUERY_ADAPTER_REVISION = "allenai/specter2_adhoc_query", "3f4448817028388648a74349ece07af4518ec5bd"
# Stored with every vector, so vectors of different models are never compared.
MODEL = f"{ADAPTER}@{ADAPTER_REVISION[:12]}"
MODELS = os.environ.get("MODELS", "/models")


def load():
    import torch
    from adapters import AutoAdapterModel
    from transformers import AutoTokenizer

    tokenizer = AutoTokenizer.from_pretrained(f"{MODELS}/base")
    model = AutoAdapterModel.from_pretrained(f"{MODELS}/base")
    model.load_adapter(f"{MODELS}/adapter", load_as="proximity")
    model.load_adapter(f"{MODELS}/query", load_as="query")
    model.eval()

    # One request at a time, so switching the active adapter is safe.
    def vectors(adapter, texts):
        model.set_active_adapters(adapter)
        inputs = tokenizer(texts, padding=True, truncation=True, max_length=512, return_tensors="pt", return_token_type_ids=False)
        with torch.inference_mode():
            return model(**inputs).last_hidden_state[:, 0, :].tolist()

    def embed(papers):
        return vectors("proximity", [p["title"] + tokenizer.sep_token + (p.get("abstract") or "") for p in papers])

    def embed_query(query):
        return vectors("query", [query])[0]

    return embed, embed_query


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.reply(200, {"model": MODEL}) if self.path == "/health" else self.reply(404, {"error": "not found"})

    def do_POST(self):
        if self.path not in ("/embed", "/query"):
            return self.reply(404, {"error": "not found"})
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/embed":
            self.reply(200, {"model": MODEL, "vectors": embed(body["papers"]) if body["papers"] else []})
        else:
            # Under the papers' model, as it is their vectors it compares with.
            self.reply(200, {"model": MODEL, "vector": embed_query(body["query"])})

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
    embed, embed_query = load()
    HTTPServer(("", int(os.environ.get("PORT", "8000"))), Handler).serve_forever()

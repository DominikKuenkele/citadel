"""
Embedder gRPC microservice.

Serves EmbedderService.Embed() using all-MiniLM-L6-v2.
The generated stubs (embed_pb2, embed_pb2_grpc) are placed in /app/gen/
by the Dockerfile build step and added to sys.path.
"""
import logging
import os
import sys
from concurrent import futures

import numpy as np

# Generated protobuf stubs are placed in /app/gen/ during Docker build.
sys.path.insert(0, "/app/gen")
import embed_pb2          # noqa: E402
import embed_pb2_grpc     # noqa: E402

import grpc               # noqa: E402

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger(__name__)

_MODEL_NAME = "all-MiniLM-L6-v2"
_model = None


def _get_model():
    global _model
    if _model is None:
        from sentence_transformers import SentenceTransformer
        logger.info("Loading sentence-transformer model '%s' …", _MODEL_NAME)
        _model = SentenceTransformer(_MODEL_NAME)
        logger.info("Embedding model ready.")
    return _model


class EmbedderServicer(embed_pb2_grpc.EmbedderServiceServicer):
    def Embed(self, request, context):
        texts = list(request.texts)
        if not texts:
            return embed_pb2.EmbedResponse(embeddings=[])

        model = _get_model()
        vecs = model.encode(
            texts,
            normalize_embeddings=True,
            batch_size=64,
            show_progress_bar=False,
        )
        blobs = [v.astype(np.float32).tobytes() for v in vecs]
        logger.info("Embed: %d texts → %d embeddings", len(texts), len(blobs))
        return embed_pb2.EmbedResponse(embeddings=blobs)


def serve():
    port = os.getenv("EMBEDDER_PORT", "50051")
    server = grpc.server(futures.ThreadPoolExecutor(max_workers=4))
    embed_pb2_grpc.add_EmbedderServiceServicer_to_server(EmbedderServicer(), server)
    server.add_insecure_port(f"[::]:{port}")
    server.start()
    logger.info("Embedder gRPC server listening on port %s", port)
    # Warm up the model so the first request is fast.
    _get_model()
    server.wait_for_termination()


if __name__ == "__main__":
    serve()

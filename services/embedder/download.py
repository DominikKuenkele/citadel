# Fetches the pinned model revisions while the image is built, so the service runs offline.
from huggingface_hub import snapshot_download

from server import ADAPTER, ADAPTER_REVISION, BASE, BASE_REVISION, MODELS

snapshot_download(BASE, revision=BASE_REVISION, local_dir=f"{MODELS}/base")
snapshot_download(ADAPTER, revision=ADAPTER_REVISION, local_dir=f"{MODELS}/adapter")

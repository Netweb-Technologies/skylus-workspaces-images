#!/usr/bin/env bash
set -Eeuo pipefail

APP="$1"

python -m pip install \
    torch==2.6.0 \
    --index-url https://download.pytorch.org/whl/cu124

python -m pip install \
    transformers==4.51.3 \
    accelerate==1.6.0 \
    sentence-transformers==4.1.0 \
    faiss-cpu==1.10.0 \
    huggingface-hub==0.30.2 \
    safetensors==0.5.3 \
    sentencepiece==0.2.0

mkdir -p "$APP/models"

export MODEL_ROOT="$APP/models"

python <<'PY'
import os
from pathlib import Path
from huggingface_hub import snapshot_download

root = Path(os.environ["MODEL_ROOT"])

models = {
    "llm": "HuggingFaceTB/SmolLM2-135M-Instruct",
    "embedding": "sentence-transformers/all-MiniLM-L6-v2"
}

for name, repo in models.items():
    snapshot_download(
        repo_id=repo,
        local_dir=str(root / name),
        ignore_patterns=[
            "*.onnx",
            "*.ot",
            "*.h5",
            "*.msgpack",
            "*.tflite",
            "onnx/*",
            "openvino/*",
            "gguf/*",
            "*.gguf",
            "pytorch_model.bin"
        ]
    )

    print("DOWNLOADED:", repo)
PY

rm -rf "$APP/models/llm/.cache" \
       "$APP/models/embedding/.cache"

chmod -R a+rX "$APP/models"

#!/usr/bin/env python3
"""Download the narration voice (Piper en_US-lessac-medium) and check it.

    python3 fetch_voice.py DEST_DIR

Used by the Docker build; the model (63 MB) isn't kept in git.
"""
import hashlib, sys, urllib.request
from pathlib import Path

BASE = "https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/en/en_US/lessac/medium/"
FILES = {
    "en_US-lessac-medium.onnx": "5efe09e69902187827af646e1a6e9d269dee769f9877d17b16b1b46eeaaf019f",
    "en_US-lessac-medium.onnx.json": "efe19c417bed055f2d69908248c6ba650fa135bc868b0e6abb3da181dab690a0",
}
dest = Path(sys.argv[1])
dest.mkdir(parents=True, exist_ok=True)
for name, sha in FILES.items():
    data = urllib.request.urlopen(BASE + name, timeout=120).read()
    digest = hashlib.sha256(data).hexdigest()
    if digest != sha:
        sys.exit(f"{name}: checksum {digest} doesn't match {sha}")
    (dest / name).write_bytes(data)
    print(f"{name}: ok ({len(data)} bytes)")

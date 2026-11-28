"""Paste this public exercise into the ACI Python REPL as directed by README."""
from pathlib import Path
import hashlib
import uuid

root = Path("/mnt/az104-data")
proof = root / "proof.txt"
if proof.exists():
    raise SystemExit("proof.txt already exists: check it; do not overwrite your previous evidence.")
content = ("KodeKloud AZ-104 learner proof: " + str(uuid.uuid4()) + "\n").encode("utf-8")
proof.write_bytes(content)
digest = hashlib.sha256(content).hexdigest()
(root / "proof.sha256").write_text(digest + "\n", encoding="ascii")
Path("/tmp/ephemeral.txt").write_text("Only in this container writable layer.\n", encoding="utf-8")
print(content.decode("utf-8"), end="")
print("Record this SHA-256 OUTSIDE the container group:", digest)

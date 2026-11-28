"""Read-only proof check, suitable for pasting into the ACI Python REPL."""
from pathlib import Path
import hashlib

root = Path("/mnt/az104-data")
content = (root / "proof.txt").read_bytes()
expected = (root / "proof.sha256").read_text(encoding="ascii").strip()
actual = hashlib.sha256(content).hexdigest()
if actual != expected:
    raise SystemExit("FAIL: content no longer matches the stored checksum.")
print(content.decode("utf-8"), end="")
print("SHA-256:", actual, "(also compare with your OUTSIDE record)")
print("Ephemeral file exists:", Path("/tmp/ephemeral.txt").exists())

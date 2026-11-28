"""Public, secret-free bootstrap; never recreate the learner's proof files."""
from pathlib import Path
import time

root = Path("/mnt/az104-data")
welcome = root / "welcome.txt"
if not welcome.exists():
    welcome.write_text(
        "KodeKloud AZ-104: write your own unique proof.txt before deleting the ACI group.\n",
        encoding="utf-8",
    )
print("Azure Files mounted; only welcome.txt is seeded. Use the README persistence checkpoints.", flush=True)
while True:
    time.sleep(60)

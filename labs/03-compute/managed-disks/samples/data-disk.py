#!/usr/bin/env python3
"""Run ONLY inside this lab's Ubuntu VM, using sudo. No third-party packages.

The only formatting path is: initialize + LUN 0 + exact IMDS name + createOption
Empty + 8 GiB + Azure SCSI alias + no signatures/partitions/mounts/swap/holders.
Recovery never formats, repairs, replays a journal, or changes a filesystem UUID.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import time
import urllib.request

GIB = 1024 ** 3
DATA = Path("/srv/az104-data")
RECOVERY = Path("/srv/az104-recovered")
STATE = Path("/var/lib/az104-p04/state.json")
V1 = b"AZ-104 course catalog v1: saved before disk growth.\n"
V2 = b"AZ-104 course catalog v2: changed after disk growth.\n"


class SafetyError(RuntimeError):
    pass


def require(condition, message):
    if not condition:
        raise SafetyError(message)


def command(*args, ok=(0,)):
    result = subprocess.run(args, text=True, capture_output=True, check=False)
    if result.returncode not in ok:
        raise SafetyError(f"{args[0]} failed: {result.stderr.strip()}")
    return result.stdout.strip()


def metadata_disk(lun, expected_name):
    # IMDS is link-local Azure platform metadata, not an external download.
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    request = urllib.request.Request(
        "http://169.254.169.254/metadata/instance/compute/storageProfile"
        "?api-version=2021-02-01", headers={"Metadata": "true"})
    with opener.open(request, timeout=10) as response:
        profile = json.load(response)
    matches = [d for d in profile.get("dataDisks", []) if str(d.get("lun")) == str(lun)]
    require(len(matches) == 1, "IMDS must identify exactly one DATA disk at the requested LUN.")
    disk = matches[0]
    require(disk.get("name") == expected_name,
            "IMDS disk name does not equal the expected ARM disk name. STOP.")
    require(bool(disk.get("managedDisk", {}).get("id")), "Expected an Azure managed data disk.")
    return disk


def walk(device):
    yield device
    for child in device.get("children", []):
        yield from walk(child)


def tree_for(device):
    records = json.loads(command(
        "lsblk", "--json", "--bytes", "--output",
        "PATH,TYPE,SIZE,FSTYPE,MOUNTPOINTS,PKNAME", device))["blockdevices"]
    require(len(records) == 1, "Ambiguous lsblk result.")
    return records[0]


def ancestors(device):
    return set(command("lsblk", "--inverse", "--noheadings", "--raw",
                       "--paths", "--output", "NAME", device).splitlines())


def root_device():
    # /proc may call the source /dev/root even when that pathname does not exist.
    # The kernel major:minor mapping is authoritative and independent of aliases.
    number = command("findmnt", "--noheadings", "--output", "MAJ:MIN", "--target", "/")
    parts = number.split(":")
    require(len(parts) == 2 and all(p.isdigit() for p in parts), "Cannot identify OS block device.")
    kernel_link = Path("/sys/dev/block") / number
    require(kernel_link.exists(), "Cannot resolve OS device in sysfs; STOP.")
    return "/dev/" + kernel_link.resolve(strict=True).name


def resolve_device(lun, expected_name, allowed_mount=None):
    disk = metadata_disk(lun, expected_name)
    alias = Path(f"/dev/disk/azure/scsi1/lun{lun}")
    require(alias.is_symlink(),
            "No Azure SCSI LUN alias. BLOCKED: inspect lsblk/HCTL and controller mapping; "
            "never substitute a guessed /dev/sdX or an NVMe path.")
    device = str(alias.resolve(strict=True))  # Equivalent to readlink -f; no /dev/sdc guess.
    require(stat.S_ISBLK(Path(device).stat().st_mode), "LUN alias is not a block device.")
    info = tree_for(device)
    require(info["type"] == "disk" and not info.get("pkname"),
            "Only a whole, directly attached managed disk is supported.")
    root = root_device()
    require(device not in ancestors(root), "REFUSED: this device contains the OS filesystem.")
    # Resource/temporary-disk aliases must never be treated as managed data.
    for reserved in ("/dev/disk/azure/root", "/dev/disk/azure/resource",
                     "/dev/disk/cloud/azure_resource"):
        if Path(reserved).exists():
            require(device not in ancestors(str(Path(reserved).resolve())),
                    "REFUSED: OS/resource/temporary disk.")
    allowed = str(allowed_mount) if allowed_mount else None
    for node in walk(info):
        mounts = [m for m in node.get("mountpoints", []) if m]
        require(all(m == allowed for m in mounts),
                "REFUSED: device or child is mounted outside the expected lab mount.")
    holders = Path("/sys/class/block") / Path(device).name / "holders"
    require(holders.is_dir() and not any(holders.iterdir()), "REFUSED: device has holders.")
    for line in Path("/proc/swaps").read_text().splitlines()[1:]:
        require(device not in ancestors(line.split()[0]), "REFUSED: device contains active swap.")
    print(f"IMDS {expected_name}, LUN {lun}: {alias} -> {device}")
    print(command("lsblk", "--paths", "--output", "NAME,HCTL,SIZE,TYPE,FSTYPE,MOUNTPOINTS", device))
    return device, disk, info


def assert_blank(info, signatures):
    require(info["size"] == 8 * GIB, "Initialization requires exactly the expected 8-GiB disk.")
    require(len(list(walk(info))) == 1, "REFUSED: partitions or child devices exist.")
    require(not info.get("fstype") and not signatures.strip(),
            "REFUSED: a filesystem/partition/RAID signature already exists. Never reformat.")
    require(not any(info.get("mountpoints", [])), "REFUSED: device is already mounted.")


def mount_at(device, target, options=None):
    require(not target.is_symlink(), "Mount directory must not be a symlink.")
    if target.is_mount():
        source = command("findmnt", "--noheadings", "--output", "SOURCE", "--mountpoint", str(target))
        require(str(Path(source).resolve()) == device, "Mount is backed by a different device.")
        return
    target.mkdir(parents=True, exist_ok=True)
    require(not any(target.iterdir()), "REFUSED: mount directory contains underlying OS files.")
    args = ["mount", "-t", "ext4"]
    if options:
        args += ["-o", options]
    command(*args, device, str(target))


def read_state():
    require(STATE.is_file() and not STATE.is_symlink(), "Missing original baseline state; STOP.")
    saved = json.loads(STATE.read_text())
    require(saved.get("schemaVersion") == 1, "Unknown baseline state format.")
    require(saved.get("sha256") == hashlib.sha256(V1).hexdigest(), "Unexpected baseline checksum.")
    return saved


def uuid_of(device):
    return command("blkid", "-s", "UUID", "-o", "value", device)


def initialize(lun, expected_name, confirmation):
    require(lun == 0 and confirmation,
            "Formatting requires LUN 0 and --confirm-format-blank-lun0 explicitly.")
    require(not STATE.exists(), "A baseline already exists. Do not initialize again.")
    device, disk, info = resolve_device(lun, expected_name)
    require(disk.get("createOption") == "Empty", "REFUSED: not the original Empty disk.")
    signatures = command("wipefs", "--no-act", "--noheadings", "--output", "TYPE", device)
    assert_blank(info, signatures)
    # This is the ONLY mkfs call in the entire helper. No -F/force option.
    command("mkfs.ext4", "-L", "az104-data", device)
    mount_at(device, DATA)
    try:
        (DATA / "course.txt").write_bytes(V1)
        command("sync")
        STATE.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        STATE.write_text(json.dumps({
            "schemaVersion": 1, "dataDiskName": expected_name,
            "uuid": uuid_of(device), "sha256": hashlib.sha256(V1).hexdigest()
        }) + "\n")
        STATE.chmod(0o600)
        print("Baseline SHA256:", hashlib.sha256(V1).hexdigest())
    finally:
        command("sync")
        command("umount", str(DATA))
    print("Original filesystem is UNMOUNTED. Take the snapshot now, BEFORE grow/change.")


def grow(lun, expected_name):
    require(lun == 0, "Only the original LUN 0 may be grown.")
    saved = read_state()
    require(saved["dataDiskName"] == expected_name, "Not the original disk name.")
    device, _, info = resolve_device(lun, expected_name, allowed_mount=DATA)
    require(len(list(walk(info))) == 1 and info.get("fstype") == "ext4",
            "This lesson supports whole-disk ext4 only, no partitions/LVM.")
    require(uuid_of(device) == saved["uuid"], "Original filesystem UUID changed; STOP.")
    rescan = Path("/sys/class/block") / Path(device).name / "device/rescan"
    require(rescan.is_file(), "No SCSI rescan path. Use documented offline resize; do not guess.")
    rescan.write_text("1\n")
    for _ in range(20):
        size = int(command("blockdev", "--getsize64", device))
        if size == 16 * GIB:
            break
        time.sleep(3)
    require(size == 16 * GIB, "Guest does not see exactly 16 GiB yet. Wait/rescan or deallocate/start.")
    mount_at(device, DATA)
    command("resize2fs", device)  # Online ext4 growth; no shrinking, partition edits or repair.
    require(os.statvfs(DATA).f_blocks * os.statvfs(DATA).f_frsize > 14 * GIB,
            "Filesystem did not expand.")
    (DATA / "course.txt").write_bytes(V2)
    command("sync")
    require(hashlib.sha256((DATA / "course.txt").read_bytes()).hexdigest() != saved["sha256"],
            "Live file must differ from the pre-snapshot checksum.")
    print(command("df", "-hT", str(DATA)))
    print("Live file is now v2 and differs from the snapshot baseline.")


def recovery_device(lun, expected_name, allow_mounted=False):
    require(lun > 0, "Recovery must be on a DIFFERENT, nonzero free LUN.")
    saved = read_state()
    require(expected_name != saved["dataDiskName"], "Recovery must be a SEPARATE managed disk.")
    device, _, info = resolve_device(
        lun, expected_name, allowed_mount=RECOVERY if allow_mounted else None)
    original, _, _ = resolve_device(0, saved["dataDiskName"], allowed_mount=DATA)
    require(device != original, "Recovery and live disk resolve to the SAME device; STOP.")
    require(len(list(walk(info))) == 1 and info.get("fstype") == "ext4",
            "Expected the existing snapshot's whole-disk ext4, NEVER an empty disk.")
    require(uuid_of(device) == saved["uuid"], "Not the expected snapshot filesystem UUID.")
    return device, saved


def verify(lun, expected_name):
    device, saved = recovery_device(lun, expected_name, allow_mounted=True)
    source = command("findmnt", "--noheadings", "--output", "SOURCE", "--mountpoint", str(RECOVERY))
    require(str(Path(source).resolve()) == device, "Recovery mount has the wrong source.")
    options = command("findmnt", "--noheadings", "--output", "OPTIONS", "--mountpoint", str(RECOVERY))
    require("ro" in options.split(","), "Recovery filesystem is not read-only.")
    require(command("blockdev", "--getro", device) == "1", "Recovery block device is not read-only.")
    digest = hashlib.sha256((RECOVERY / "course.txt").read_bytes()).hexdigest()
    require(digest == saved["sha256"], "Recovered checksum does NOT equal the v1 baseline.")
    require(DATA.is_mount() and (DATA / "course.txt").read_bytes() == V2,
            "Original v2 file must still exist independently on the live disk.")
    print("VERIFIED: separate read-only recovered disk has the earlier v1 checksum:", digest)
    print("VERIFIED: live disk still has v2. This was snapshot recovery, not vaulted Backup.")


def recover(lun, expected_name):
    device, _ = recovery_device(lun, expected_name)
    command("blockdev", "--setro", device)
    # Snapshot clones duplicate the ext4 UUID. Mount by verified DEVICE, never UUID=.
    # noload prevents ext4 journal replay; the snapshot was taken with the source unmounted.
    mount_at(device, RECOVERY, options="ro,noload")
    verify(lun, expected_name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["inspect", "initialize", "grow", "recover", "verify"])
    parser.add_argument("lun", type=int)
    parser.add_argument("disk_name")
    parser.add_argument("--confirm-format-blank-lun0", action="store_true")
    args = parser.parse_args()
    require(os.geteuid() == 0, "Run this helper with sudo INSIDE the lab VM.")
    require(0 <= args.lun <= 63, "Invalid managed-disk LUN.")
    if args.action == "inspect":
        resolve_device(args.lun, args.disk_name)
    elif args.action == "initialize":
        initialize(args.lun, args.disk_name, args.confirm_format_blank_lun0)
    else:
        {"grow": grow, "recover": recover, "verify": verify}[args.action](args.lun, args.disk_name)


if __name__ == "__main__":
    try:
        main()
    except (SafetyError, OSError, ValueError, KeyError) as error:
        sys.exit(f"BLOCKED: {error}")

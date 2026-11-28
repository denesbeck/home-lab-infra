#!/usr/bin/env python3
"""Check every local photo against its S3 copy by size and ETag, without restoring anything.

S3 lists an ETag for every object, including Deep Archive ones. With SSE-S3 it is the MD5
of the file, or for multipart uploads the MD5 of the part MD5s plus "-<parts>". The AWS
CLI uploads files >= 8 MiB in 8 MiB parts, so the expected ETag can be computed locally.
"""

import argparse
import fcntl
import hashlib
import json
import os
import subprocess
import sys
import time
from datetime import datetime

PART_SIZE = 8 * 1024 * 1024  # AWS CLI default multipart_threshold and multipart_chunksize
EXCLUDED_NAMES = {".DS_Store", "Thumbs.db", "desktop.ini"}  # must match the sync excludes
M = "offsite_photos_verify"


def log(msg):
    print(f"{time.strftime('%Y-%m-%d %H:%M:%S')} - {msg}", flush=True)


def expected_etag(path, size):
    digests = []
    with open(path, "rb") as f:
        while chunk := f.read(PART_SIZE):
            digests.append(hashlib.md5(chunk).digest())
    if size < PART_SIZE:
        return digests[0].hex() if digests else hashlib.md5(b"").hexdigest()
    return f"{hashlib.md5(b''.join(digests)).hexdigest()}-{len(digests)}"


def local_files(source):
    for root, dirs, files in os.walk(source):
        if root == source and "lost+found" in dirs:
            dirs.remove("lost+found")
        for name in files:
            if name in EXCLUDED_NAMES or name.startswith("._"):
                continue
            path = os.path.join(root, name)
            if os.path.isfile(path) and not os.path.islink(path):
                yield path


def remote_objects(bucket, prefix):
    out = subprocess.run(
        ["aws", "s3api", "list-objects-v2", "--bucket", bucket, "--prefix", prefix,
         "--query", "Contents[].[Key,Size,ETag,LastModified]", "--output", "json"],
        check=True, capture_output=True, text=True,
    ).stdout
    rows = json.loads(out) or []
    return {k: (s, e.strip('"'), datetime.fromisoformat(m).timestamp()) for k, s, e, m in rows}


def write_metrics(path, values):
    lines = []
    for name, (help_text, value) in values.items():
        lines += [f"# HELP {M}_{name} {help_text}", f"# TYPE {M}_{name} gauge", f"{M}_{name} {value}"]
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        f.write("\n".join(lines) + "\n")
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)


def read_metric(path, name, default=0):
    try:
        with open(path) as f:
            for line in f:
                parts = line.split()
                if len(parts) == 2 and parts[0] == f"{M}_{name}":
                    return parts[1]
    except FileNotFoundError:
        pass
    return default


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--source", default="/mnt/photos")
    p.add_argument("--bucket", required=True)
    p.add_argument("--prefix", default="photos/")
    p.add_argument("--lock", default="/run/backup-offsite-photos.lock")
    p.add_argument("--metrics-file", help="node-exporter textfile; omit for a dry run")
    p.add_argument("--max-listed", type=int, default=20, help="mismatches to print")
    a = p.parse_args()

    started = int(time.time())
    last_success = read_metric(a.metrics_file, "last_success_timestamp_seconds") if a.metrics_file else 0

    def finish(success, checked=0, mismatched=0, pending=0, extra=0):
        if not a.metrics_file:
            return
        nonlocal last_success
        if success:
            last_success = int(time.time())
        write_metrics(a.metrics_file, {
            "success": ("Whether the last verification run completed (1 = yes, 0 = no).", int(success)),
            "last_run_timestamp_seconds": ("Unix time the last verification run finished.", int(time.time())),
            "last_success_timestamp_seconds": ("Unix time of the last completed verification run.", last_success),
            "duration_seconds": ("How long the last verification run took.", int(time.time()) - started),
            "checked_files": ("Local files compared against S3 in the last run.", checked),
            "mismatched_files": ("Files whose S3 ETag differs from the local content (same size, not newer).", mismatched),
            "pending_files": ("Files the next sync would upload (new or changed since the last upload).", pending),
            "extra_objects": ("S3 objects with no local file (kept on purpose: the sync never deletes).", extra),
        })

    # Shares the sync job's lock so an upload in progress can't show up as a mismatch.
    lock = open(a.lock, "a")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        log(f"{a.lock} is held by a running sync - skipping this run")
        return 0

    if not os.path.ismount(a.source):
        log(f"ERROR: {a.source} is not a mounted filesystem")
        finish(False)
        return 1

    try:
        remote = remote_objects(a.bucket, a.prefix)
    except (subprocess.CalledProcessError, ValueError) as e:
        log(f"ERROR: listing s3://{a.bucket}/{a.prefix} failed: {getattr(e, 'stderr', e)}")
        finish(False)
        return 1
    log(f"Listed {len(remote)} objects under s3://{a.bucket}/{a.prefix}")

    checked = mismatched = pending = 0
    seen = set()
    for path in local_files(a.source):
        key = a.prefix + os.path.relpath(path, a.source)
        seen.add(key)
        st = os.stat(path)
        obj = remote.get(key)
        # Exactly what `aws s3 sync` would upload next: missing, size differs, or local newer.
        if obj is None or obj[0] != st.st_size or st.st_mtime > obj[2]:
            pending += 1
            if pending <= a.max_listed:
                log(f"PENDING {key} ({'missing off-site' if obj is None else 'changed since upload'})")
            continue
        try:
            etag = expected_etag(path, st.st_size)
        except OSError as e:
            mismatched += 1
            log(f"MISMATCH {key}: local read failed: {e}")
            continue
        checked += 1
        if etag != obj[1]:
            mismatched += 1
            if mismatched <= a.max_listed:
                log(f"MISMATCH {key}: local {etag} != s3 {obj[1]}")

    extra = len(set(remote) - seen)
    log(f"Checked {checked} files: {mismatched} mismatched, {pending} pending upload, {extra} only off-site")
    finish(True, checked, mismatched, pending, extra)
    return 0


if __name__ == "__main__":
    sys.exit(main())

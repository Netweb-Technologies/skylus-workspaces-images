#!/usr/bin/env python3

import json
import os
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time

from pathlib import Path, PurePosixPath


# ==========================================================
# Configuration
# ==========================================================

NAMESPACE = sys.argv[1]
POD_NAME = sys.argv[2]

LOCAL_UPLOADS = Path("/home/kasm-user/Uploads")
LOCAL_DOWNLOADS = Path("/home/kasm-user/Downloads")

REMOTE_UPLOADS = "/workspace/Uploads"
REMOTE_DOWNLOADS = "/workspace/Downloads"

SYNC_INTERVAL = 5
TRANSFER_TIMEOUT = 1800

os.umask(0o077)


def log(message):
    print(f"[file-bridge] {message}", flush=True)


def stop(signum, frame):
    raise SystemExit(0)


signal.signal(signal.SIGTERM, stop)
signal.signal(signal.SIGINT, stop)


# ==========================================================
# Remote filesystem helper
# Runs inside the assigned Jupyter GPU pod
# ==========================================================

REMOTE_HELPER = r'''
import sys
import os
import json
import stat
import shutil
import tempfile

from pathlib import Path, PurePosixPath

os.umask(0o077)

action = sys.argv[1]


def allowed(name):
    return (
        not name.startswith(".")
        and not name.endswith((
            ".tmp", ".part", ".crdownload", ".swp"
        ))
        and not any(ord(c) < 32 for c in name)
    )


def signature(st):
    return [
        st.st_size,
        st.st_mtime_ns,
        st.st_ino
    ]


def safe_path(root, relative):
    root = Path(root)
    rel = PurePosixPath(relative)

    if (
        rel.is_absolute()
        or not rel.parts
        or any(
            p in ("", ".", "..") or not allowed(p)
            for p in rel.parts
        )
    ):
        raise ValueError("Invalid relative path")

    if root.is_symlink():
        raise ValueError("Symlink root rejected")

    current = root

    for part in rel.parts:
        current = current / part

        if current.is_symlink():
            raise ValueError("Symlink rejected")

    if not current.resolve().is_relative_to(root.resolve()):
        raise ValueError("Path outside root")

    return current


if action == "init":

    for folder in (
        "/workspace/Uploads",
        "/workspace/Downloads"
    ):
        path = Path(folder)

        if path.is_symlink():
            raise ValueError("Symlink folder rejected")

        path.mkdir(parents=True, exist_ok=True)


elif action == "list":

    root = Path(sys.argv[2])
    result = {}

    if root.is_symlink():
        raise ValueError("Symlink root rejected")

    for directory, dirs, files in os.walk(
        root, followlinks=False
    ):
        dirs[:] = [
            d for d in dirs
            if allowed(d)
            and not (Path(directory) / d).is_symlink()
        ]

        for name in files:

            if not allowed(name):
                continue

            path = Path(directory) / name

            try:
                st = path.lstat()

                if stat.S_ISREG(st.st_mode):
                    relative = path.relative_to(root).as_posix()
                    result[relative] = signature(st)

            except FileNotFoundError:
                continue

    print(json.dumps(result))


elif action == "upload":

    root = sys.argv[2]
    relative = sys.argv[3]
    expected_size = int(sys.argv[4])

    target = safe_path(root, relative)
    target.parent.mkdir(parents=True, exist_ok=True)

    # Never overwrite an existing notebook or dataset.
    if target.exists():
        # Drain stdin before returning.
        while sys.stdin.buffer.read(1024 * 1024):
            pass

        print("EXISTS")
        sys.exit(0)

    fd, temporary = tempfile.mkstemp(
        prefix=".bridge-",
        dir=str(target.parent)
    )

    try:
        with os.fdopen(fd, "wb") as output:
            shutil.copyfileobj(
                sys.stdin.buffer,
                output,
                length=1024 * 1024
            )

        if os.stat(temporary).st_size != expected_size:
            raise RuntimeError("Incomplete upload")

        # Atomic creation without replacing an existing file.
        try:
            os.link(temporary, target)
            print("OK")
        except FileExistsError:
            print("EXISTS")

    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


elif action == "download":

    root = sys.argv[2]
    relative = sys.argv[3]
    expected = json.loads(sys.argv[4])

    source = safe_path(root, relative)

    fd = os.open(
        source,
        os.O_RDONLY | os.O_NOFOLLOW
    )

    with os.fdopen(fd, "rb") as input_file:

        before = os.fstat(input_file.fileno())

        if not stat.S_ISREG(before.st_mode):
            raise ValueError("Not a regular file")

        if signature(before) != expected:
            raise RuntimeError("File changed before transfer")

        shutil.copyfileobj(
            input_file,
            sys.stdout.buffer,
            length=1024 * 1024
        )

        sys.stdout.buffer.flush()

        after = os.fstat(input_file.fileno())

        if signature(after) != expected:
            raise RuntimeError("File changed during transfer")
'''


# ==========================================================
# Kubernetes execution
# ==========================================================

def remote_command(action, *args):

    return [
        "kubectl",
        "exec",
        "-i",
        "-n", NAMESPACE,
        POD_NAME,
        "-c", "jupyter",
        "--",
        "python3",
        "-c", REMOTE_HELPER,
        action,
        *map(str, args)
    ]


def remote(action, *args, **kwargs):

    return subprocess.run(
        remote_command(action, *args),
        check=True,
        timeout=TRANSFER_TIMEOUT,
        **kwargs
    )


# ==========================================================
# Local filesystem helpers
# ==========================================================

def allowed(name):

    return (
        not name.startswith(".")
        and not name.endswith((
            ".tmp", ".part", ".crdownload", ".swp"
        ))
        and not any(ord(c) < 32 for c in name)
    )


def signature(st):

    return [
        st.st_size,
        st.st_mtime_ns,
        st.st_ino
    ]


def safe_path(root, relative):

    root = Path(root)
    rel = PurePosixPath(relative)

    if (
        rel.is_absolute()
        or not rel.parts
        or any(
            p in ("", ".", "..") or not allowed(p)
            for p in rel.parts
        )
    ):
        raise ValueError("Invalid relative path")

    if root.is_symlink():
        raise ValueError("Symlink root rejected")

    current = root

    for part in rel.parts:

        current = current / part

        if current.is_symlink():
            raise ValueError("Symlink rejected")

    if not current.resolve().is_relative_to(root.resolve()):
        raise ValueError("Path outside root")

    return current


def scan_local(root):

    result = {}

    if root.is_symlink():
        raise ValueError("Symlink root rejected")

    for directory, dirs, files in os.walk(
        root, followlinks=False
    ):

        dirs[:] = [
            d for d in dirs
            if allowed(d)
            and not (Path(directory) / d).is_symlink()
        ]

        for name in files:

            if not allowed(name):
                continue

            path = Path(directory) / name

            try:
                st = path.lstat()

                if stat.S_ISREG(st.st_mode):

                    relative = path.relative_to(root).as_posix()
                    result[relative] = signature(st)

            except FileNotFoundError:
                continue

    return result


def scan_remote():

    result = remote(
        "list",
        REMOTE_DOWNLOADS,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE
    )

    return json.loads(result.stdout.decode("utf-8"))


# ==========================================================
# Upload: Kasm -> Jupyter
# ==========================================================

def upload(relative, expected):

    source = safe_path(LOCAL_UPLOADS, relative)

    fd = os.open(
        source,
        os.O_RDONLY | os.O_NOFOLLOW
    )

    with os.fdopen(fd, "rb") as input_file:

        before = os.fstat(input_file.fileno())

        if not stat.S_ISREG(before.st_mode):
            return False

        if signature(before) != expected:
            return False

        result = remote(
            "upload",
            REMOTE_UPLOADS,
            relative,
            expected[0],
            stdin=input_file,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE
        )

        after = os.fstat(input_file.fileno())

        if signature(after) != expected:

            log(f"Upload source changed: {relative!r}")
            return False

    status = result.stdout.decode().strip()

    if status == "OK":

        log(f"UPLOAD complete: {relative!r}")
        return True

    if status == "EXISTS":

        log(f"UPLOAD preserved existing file: {relative!r}")
        return True

    raise RuntimeError("Unexpected upload result")


# ==========================================================
# Download: Jupyter -> Kasm
# ==========================================================

def download(relative, expected):

    target = safe_path(LOCAL_DOWNLOADS, relative)

    target.parent.mkdir(
        parents=True,
        exist_ok=True
    )

    fd, temporary = tempfile.mkstemp(
        prefix=".bridge-",
        dir=str(target.parent)
    )

    try:

        with os.fdopen(fd, "wb") as output:

            remote(
                "download",
                REMOTE_DOWNLOADS,
                relative,
                json.dumps(expected),
                stdin=subprocess.DEVNULL,
                stdout=output,
                stderr=subprocess.PIPE
            )

        if os.stat(temporary).st_size != expected[0]:
            raise RuntimeError("Incomplete download")

        # Recheck destination before publishing.
        target = safe_path(
            LOCAL_DOWNLOADS,
            relative
        )

        if target.exists() and not target.is_file():
            raise ValueError("Invalid download destination")

        os.chmod(temporary, 0o644)

        # Publish the complete file atomically.
        os.replace(temporary, target)

        log(f"DOWNLOAD complete: {relative!r}")

        return True

    finally:

        if os.path.exists(temporary):
            os.unlink(temporary)


# ==========================================================
# Main synchronization loop
# ==========================================================

def main():

    log(f"Starting file bridge for {NAMESPACE}/{POD_NAME}")

    for directory in (
        LOCAL_UPLOADS,
        LOCAL_DOWNLOADS
    ):

        if directory.is_symlink():
            raise ValueError("Symlink folder rejected")

        directory.mkdir(
            parents=True,
            exist_ok=True
        )

    remote(
        "init",
        stdin=subprocess.DEVNULL
    )

    log("Kasm Uploads and Downloads initialized")
    log("Jupyter Uploads and Downloads initialized")
    log(f"Synchronization interval: {SYNC_INTERVAL}s")

    previous_uploads = {}
    previous_downloads = {}

    completed_uploads = {}
    completed_downloads = {}

    while True:

        try:

            current_uploads = scan_local(LOCAL_UPLOADS)

            for relative, current in current_uploads.items():

                # Wait until the file is stable across two scans.
                if previous_uploads.get(relative) != current:
                    continue

                if completed_uploads.get(relative) == current:
                    continue

                try:

                    if upload(relative, current):
                        completed_uploads[relative] = current

                except Exception as error:

                    log(
                        f"UPLOAD failed: "
                        f"{relative!r}: {error.__class__.__name__}"
                    )

            previous_uploads = current_uploads

            current_downloads = scan_remote()

            for relative, current in current_downloads.items():

                if previous_downloads.get(relative) != current:
                    continue

                if completed_downloads.get(relative) == current:

                    local_file = safe_path(
                        LOCAL_DOWNLOADS,
                        relative
                    )

                    if local_file.is_file():
                        continue

                try:

                    if download(relative, current):
                        completed_downloads[relative] = current

                except Exception as error:

                    log(
                        f"DOWNLOAD failed: "
                        f"{relative!r}: {error.__class__.__name__}"
                    )

            previous_downloads = current_downloads

        except Exception as error:

            log(
                f"Synchronization error: "
                f"{error.__class__.__name__}"
            )

        time.sleep(SYNC_INTERVAL)


if __name__ == "__main__":

    try:
        main()

    finally:
        log("File bridge stopped")

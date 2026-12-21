import argparse
import fcntl
import gzip
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import subprocess
import sys
import tarfile
import tempfile


# Pi regenerates package downloads, while history and project trust belong to this device.
LOCAL_PATHS = (
    "sessions", "npm", "git", "tmp", "trust.json", "crashes.json", "pi-debug.log",
    "mcp.log", "mcp.log.1", "auth.json.lock", "settings.json.lock", "trust.json.lock",
)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read_optional(path):
    try:
        return path.read_bytes()
    except FileNotFoundError:
        return None


def write_atomic(path, data, before_replace=None):
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=f".{path.name}.", delete=False) as file:
        temporary = Path(file.name)
        try:
            file.write(data)
            file.flush()
            os.fsync(file.fileno())
            if before_replace is not None:
                before_replace()
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


class Vault:
    def __init__(self):
        self.agent = Path(os.environ["PI_CODING_AGENT_DIR"])
        self.state = Path(os.environ["PI_VAULT_STATE"])
        self.repo = Path(os.environ["PI_VAULT_REPO"])
        self.archive = self.repo / "secrets/pi-agent.age"
        self.baseline = self.state / "baseline.json"
        self.identity = Path(os.environ["PI_VAULT_IDENTITY"])
        self.recipients = Path(os.environ["PI_VAULT_RECIPIENTS"])
        for directory in (self.agent.parent, self.agent, self.state):
            if directory.is_symlink():
                raise ValueError(f"Expected a private directory at {directory}")
            directory.mkdir(parents=True, exist_ok=True)
            directory.chmod(0o700)

    def snapshot(self):
        return subprocess.check_output([
            "tar", "--format=gnu", "--sort=name", "--mtime=@0",
            "--numeric-owner", "--owner=0", "--group=0", "--mode=u+rwX,go-rwx",
            "--anchored", *(f"--exclude=./{name}" for name in LOCAL_PATHS),
            "-C", self.agent, "-cf", "-", ".",
        ])

    @staticmethod
    def unpack(snapshot, destination):
        with tarfile.open(fileobj=io.BytesIO(snapshot), mode="r:") as archive:
            members = archive.getmembers()
            if not members or members[0].name != "." or not members[0].isdir():
                raise ValueError("The Pi archive is missing its agent directory")
            for member in members:
                parts = PurePosixPath(member.name).parts
                if member.name.startswith("/") or ".." in parts or (parts and parts[0] in LOCAL_PATHS):
                    raise ValueError("The Pi archive contains an invalid path")
            archive.extractall(destination, members=members, filter="data")

    def read_archive(self):
        if not (self.repo / ".git").exists() or not self.archive.parent.is_dir():
            raise ValueError(f"Config checkout is unavailable at {self.repo}")
        if self.archive.is_symlink() or self.archive.parent.is_symlink():
            raise ValueError("The Pi archive and its parent must reside directly in the checkout")
        return read_optional(self.archive)

    def verify_archive(self, original):
        if self.read_archive() != original:
            raise ValueError("The repo archive changed during sync. Retry pi-vault sync.")

    def encrypt(self, snapshot):
        encrypted = subprocess.check_output(
            ["age", "--encrypt", "--recipients-file", self.recipients],
            input=gzip.compress(snapshot, mtime=0),
        )
        self.decrypt(encrypted)
        return encrypted

    def decrypt(self, encrypted):
        if not self.identity.is_file():
            raise ValueError(f"Install your user age identity at {self.identity}")
        try:
            return subprocess.check_output(
                ["age", "--decrypt", "--identity", self.identity], input=encrypted,
            )
        except subprocess.CalledProcessError:
            raise ValueError(
                f"Age could not decrypt the Pi archive with {self.identity}. "
                "Check that the archive was encrypted for your user age key."
            ) from None

    def save(self, snapshot, original):
        # Validate links and file types before publishing a snapshot another device must unpack.
        with tempfile.TemporaryDirectory(dir=self.state) as staging:
            self.unpack(snapshot, staging)
        encrypted = self.encrypt(snapshot)
        write_atomic(self.archive, encrypted, lambda: self.verify_archive(original))
        return encrypted

    def restore(self, snapshot, local, encrypted):
        with tempfile.TemporaryDirectory(dir=self.state) as staging:
            self.unpack(snapshot, staging)
            self.verify_archive(encrypted)
            if self.snapshot() != local:
                raise ValueError("Local Pi configuration changed during sync. Retry pi-vault sync.")
            subprocess.run([
                "rsync", "--archive", "--hard-links", "--checksum", "--delay-updates", "--delete-delay",
                *(f"--exclude=/{name}" for name in LOCAL_PATHS),
                f"{staging}/", f"{self.agent}/",
            ], check=True)

    def backup(self, encrypted):
        with tempfile.NamedTemporaryFile(dir=self.state, prefix="backup-", suffix=".age",
                                         delete=False) as file:
            file.write(encrypted)
            print(f"Previous snapshot saved to {file.name}")

    def sync(self, choice=None, quiet=False):
        encrypted = self.read_archive()
        cipher_hash = None if encrypted is None else digest(encrypted)
        base = json.loads(read_optional(self.baseline) or "{}")
        local = self.snapshot()
        local_hash = digest(local)
        with tarfile.open(fileobj=io.BytesIO(local), mode="r:") as archive:
            empty = len(archive.getmembers()) == 1  # Only the agent directory exists.

        if choice is None and encrypted is None and base:
            raise ValueError("The repo archive disappeared. Restore it in Git or run pi-vault sync --use-local.")
        if choice is None and cipher_hash == base.get("archive") and local_hash == base.get("local"):
            if not quiet:
                print("Pi configuration is up to date.")
            return

        if choice is None and encrypted is None and empty:
            return

        if choice == "local" or (choice is None and cipher_hash == base.get("archive")):
            if choice == "local" and encrypted is not None:
                self.backup(encrypted)
            encrypted = self.save(local, encrypted)
            print(f"Saved {self.archive.relative_to(self.repo)}")
        else:
            if encrypted is None:
                raise ValueError("There is no Pi repo archive to restore.")
            incoming = gzip.decompress(self.decrypt(encrypted))
            if digest(incoming) != local_hash:
                if choice != "repo" and not (empty and not base) and local_hash != base.get("local"):
                    raise ValueError(
                        "Pi configuration changed here and in the repo. Choose pi-vault sync "
                        "--use-local or --use-repo. The other snapshot will be backed up."
                    )
                if choice == "repo":
                    self.backup(self.encrypt(local))
                self.restore(incoming, local, encrypted)
                local_hash = digest(self.snapshot())
                print("Restored Pi configuration from the repo archive.")

        write_atomic(self.baseline, json.dumps({
            "archive": digest(encrypted), "local": local_hash,
        }).encode())


def main(args):
    os.umask(0o077)
    vault = Vault()
    launching = args[:1] == ["run"]
    if not launching:
        parser = argparse.ArgumentParser(prog="pi-vault")
        parser.add_argument("command", choices=["sync"])
        parser.add_argument("--quiet", action="store_true")
        choices = parser.add_mutually_exclusive_group()
        choices.add_argument("--use-local", dest="choice", action="store_const", const="local")
        choices.add_argument("--use-repo", dest="choice", action="store_const", const="repo")
        options = parser.parse_args(args)

    # The gate serializes lock changes and sync. Running Pi processes share the active lock.
    with (vault.state / "gate.lock").open("a") as gate, (vault.state / "active.lock").open("a") as active:
        fcntl.flock(gate, fcntl.LOCK_EX)
        try:
            fcntl.flock(active, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            if not launching:
                if not options.quiet:
                    print("Pi is running. Sync will resume when the last Pi process exits.")
                return 0
        else:
            vault.sync(None if launching else options.choice, quiet=launching or options.quiet)
        if not launching:
            return 0
        fcntl.flock(active, fcntl.LOCK_SH)
        fcntl.flock(gate, fcntl.LOCK_UN)
        try:
            result = subprocess.call([os.environ["PI_VAULT_PI"], *args[1:]], pass_fds=(active.fileno(),))
        finally:
            active.close()
            main(["sync", "--quiet"])
        return result if result >= 0 else 128 - result


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (OSError, ValueError, tarfile.TarError, subprocess.CalledProcessError) as error:
        print(f"pi-vault: {error}", file=sys.stderr)
        sys.exit(1)

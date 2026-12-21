import argparse
import codecs
from contextlib import contextmanager, ExitStack
import fcntl
import hashlib
from itertools import cycle
import os
from pathlib import Path
import secrets
import select
import shlex
import shutil
import subprocess
import sys
import tempfile
import termios
import time
import unicodedata
import uuid

from proxy_bridge import proxy_relay
from terminal import TerminalOutput


def append_archive(destination, directory, entries):
    names = b"".join(os.fsencode(name) + b"\0" for name in entries)
    with destination.open("ab") as archive:
        # The kernel expects an uncompressed cpio header at a four-byte boundary.
        archive.write(b"\0" * (-archive.tell() % 4))
        archive.flush()
        subprocess.run(
            ["cpio", "--null", "--create", "--format=newc", "--owner=0:0", "--quiet"],
            cwd=directory,
            input=names,
            stdout=archive,
            check=True,
        )


def store_entries(executable):
    path = Path(executable)
    if path.parts[:3] != ("/", "nix", "store") or len(path.parts) < 5 or ".." in path.parts:
        raise ValueError("use a guest command name, a /nix/store/... executable, or --file")
    if not path.is_file() or not os.access(path, os.X_OK):
        raise ValueError("the Nix store executable is missing or is not executable")
    root = Path(*path.parts[:4])
    closure = subprocess.check_output(
        ["nix-store", "--query", "--requisites", str(root)], text=True
    )
    yield "nix"
    yield "nix/store"
    for store_path in closure.splitlines():
        yield store_path.lstrip("/")
        if not Path(store_path).is_symlink():
            for directory, dirs, files in os.walk(store_path):
                for name in dirs + files:
                    yield (Path(directory) / name).as_posix().lstrip("/")


def make_guest_initrd(args, workdir):
    archive = workdir / "guest.initrd"
    shutil.copyfile(args.initrd, archive)
    if args.gui:
        with archive.open("ab") as destination, open(args.gui_initrd, "rb") as gui:
            destination.write(b"\0" * (-destination.tell() % 4))
            shutil.copyfileobj(gui, destination)
    command = args.command.copy()
    files = []
    if args.file:
        guest_app = workdir / "sandbox-app"
        shutil.copyfile(command[0], guest_app)
        guest_app.chmod(0o555)
        files.append(guest_app.name)
        command[0] = "/sandbox-app"
    elif "/" in command[0]:
        append_archive(archive, "/", store_entries(command[0]))
    (workdir / "etc").mkdir()
    (workdir / "etc/machine-id").write_text(uuid.uuid4().hex + "\n")
    (workdir / "etc/hostname").write_text("sandbox-" + secrets.token_hex(6) + "\n")
    setup_shell = b"""
if [ ! -e "$HOME/.zshrc" ] && [ ! -L "$HOME/.zshrc" ]; then
    (set -C; printf '%s\\n' '# Shared shell settings are loaded from /etc/zshrc.' > "$HOME/.zshrc") 2>/dev/null || :
fi
"""
    (workdir / "sandbox-command").write_bytes(
        setup_shell + b"exec " + os.fsencode(shlex.join(command)) + b"\n"
    )
    (workdir / "sandbox-settings").write_text(
        f"app_uid={os.getuid() if args.agent else 1000}\n"
        f"app_gid={os.getgid() if args.agent else 1000}\n"
        f"share_workspace={int(args.agent)}\n"
        f"proxy_network={int(args.agent and not args.offline)}\n"
        f"interactive_console={int(args.interactive)}\n"
        f"signal_ready={int(args.show_intro or args.gui)}\n"
        f"gui_enabled={int(args.gui)}\n"
        f"terminal_type={'xterm-256color' if args.interactive else 'dumb'}\n"
        f"terminal_rows={args.terminal_size.lines or 24}\n"
        f"terminal_cols={args.terminal_size.columns or 80}\n"
    )
    append_archive(
        archive, workdir,
        ["etc", "etc/machine-id", "etc/hostname", "sandbox-command", "sandbox-settings", *files],
    )


def make_guest_disk(disk, size_mib):
    partition_mib = size_mib - 4
    with disk.open("wb") as stream:
        stream.truncate(size_mib * 1024 * 1024)
    layout = (
        f"label: gpt\nlabel-id: {uuid.uuid4()}\n"
        f"start=2048, size={partition_mib * 2048}, type=L, uuid={uuid.uuid4()}\n"
    )
    subprocess.run(
        ["sfdisk", "--quiet", "--no-reread", str(disk)], input=layout, text=True, check=True
    )
    subprocess.run(
        ["mke2fs", "-q", "-F", "-t", "ext4", "-b", "4096", "-U", str(uuid.uuid4()),
         "-E", "offset=1048576", str(disk), str(partition_mib * 256)],
        check=True,
    )


@contextmanager
def persistent_disk(workspace):
    project_id = hashlib.sha256(os.fsencode(workspace)).hexdigest()
    state_home = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state").resolve()
    state_dir = state_home / "fingerprint-sandbox" / project_id
    if state_dir.is_relative_to(workspace):
        raise ValueError("the workspace contains the VM state directory; run from the project directory")
    state_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (state_dir / "lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise ValueError("a VM is already running for this workspace") from error
        disk = state_dir / "disk.raw"
        if not disk.exists():
            with tempfile.TemporaryDirectory(prefix="new-disk-", dir=state_dir) as temporary:
                pending = Path(temporary) / "disk.raw"
                make_guest_disk(pending, 8192)
                pending.chmod(0o600)
                pending.replace(disk)
        yield disk


def run_guest(args, workdir, workspace, disk):
    system_uuid = str(uuid.uuid4())
    mac = "02:" + ":".join(f"{byte:02x}" for byte in secrets.token_bytes(5))
    wwn = "0x5" + secrets.token_hex(8)[1:]
    proxied = args.agent and not args.offline
    network = "user,id=isolated,ipv6=off" if proxied else "hubport,id=isolated,hubid=0"
    if args.gui:
        network = "user,id=isolated,ipv6=off"
        if not proxied:
            network += ",restrict=on"
        network += ",hostfwd=unix:/vm/gui.sock-10.0.2.15:5900"
    qemu = [
        args.qemu,
        "-no-user-config", "-nodefaults", "-no-reboot", "-display", "none",
        "-machine", "q35", "-accel", "tcg", "-cpu", "qemu64", "-smp", "2",
        "-m", "4096" if args.agent else "1024",
        "-sandbox", "on,obsolete=deny,elevateprivileges=deny,resourcecontrol=deny,spawn=deny",
        "-monitor", "none",
        "-chardev", "stdio,id=console,signal=" + ("off" if args.interactive else "on"),
        "-serial", "chardev:console", "-serial", "file:status",
        "-nic", "none", "-netdev", network,
        "-device", f"e1000,netdev=isolated,mac={mac}",
        "-uuid", system_uuid,
        "-smbios", f"type=1,manufacturer=QEMU,product=Sandbox,uuid={system_uuid},serial={secrets.token_hex(12)}",
        "-smbios", f"type=2,manufacturer=QEMU,product=Sandbox,serial={secrets.token_hex(12)}",
        "-smbios", f"type=3,manufacturer=QEMU,serial={secrets.token_hex(12)}",
        "-drive", "if=none,id=work,format=raw,file=" + ("/disk.raw" if args.agent else "disk.raw"),
        "-device", f"ide-hd,drive=work,bus=ide.0,serial={secrets.token_hex(10)},wwn={wwn}",
        "-kernel", args.kernel, "-initrd", "guest.initrd",
        "-append", "console=ttyS0 quiet loglevel=0 panic=-1",
    ]
    if args.agent:
        qemu.extend([
            "-virtfs", "local,path=/project,mount_tag=workspace,security_model=none,multidevs=forbid",
        ])
        qemu = [
            args.bwrap, "--unshare-net", "--unshare-pid", "--unshare-ipc", "--unshare-uts",
            "--die-with-parent", "--ro-bind", "/nix/store", "/nix/store",
            "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/tmp",
            "--bind", str(workdir), "/vm", "--chdir", "/vm",
            "--bind", str(workspace), "/project", "--bind", str(disk), "/disk.raw",
            "--", *([args.start_network] if proxied else []), *qemu,
        ]
    with ExitStack() as stack:
        if args.interactive:
            tty = sys.stdin.fileno()
            stack.callback(termios.tcsetattr, tty, termios.TCSANOW, termios.tcgetattr(tty))
        process = stack.enter_context(subprocess.Popen(
            qemu, cwd=workdir, env={"LANG": "C", "TZ": "UTC"},
            stdin=None if args.interactive else subprocess.DEVNULL, stdout=subprocess.PIPE,
        ))
        try:
            pending = b""
            if args.show_intro or args.gui:
                ready, pending = wait_for_guest(process.stdout, workspace, proxied, args.show_intro, args.gui)
                if ready and args.gui:
                    viewer = subprocess.Popen(
                        [args.viewer, str(workdir / "gui.sock")],
                        stdin=subprocess.DEVNULL, stdout=sys.stderr,
                    )
                    stack.callback(stop_viewer, viewer)
            copy_output(process.stdout, args.interactive, pending)
            if process.wait():
                raise ValueError(f"QEMU exited with status {process.returncode}")
        except BaseException:
            if process.poll() is None:
                process.kill()
            raise

    status = (workdir / "status").read_text().strip()
    if status == "error":
        raise ValueError("the guest could not set up its disks or network")
    if not status.isascii() or not status.isdecimal() or int(status) > 255:
        raise ValueError("the guest stopped without reporting an application exit status")
    return int(status)


def plain_text(value):
    return "".join(
        char for char in value
        if char in "\n\t" or unicodedata.category(char) not in {"Cc", "Cf"}
    )


def stop_viewer(viewer):
    if viewer.poll() is None:
        viewer.terminate()
        try:
            viewer.wait(timeout=3)
        except subprocess.TimeoutExpired:
            viewer.kill()
            viewer.wait()


def wait_for_guest(stream, workspace, proxied, show_intro, gui):
    frames = cycle("⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏")
    started = time.monotonic()
    clear_line = "\r\x1b[2K"
    pending = b""
    try:
        while True:
            elapsed = time.monotonic() - started
            if show_intro:
                print(f"{clear_line}{next(frames)} Agent VM · загрузка  {elapsed:4.1f} с",
                      end="", file=sys.stderr, flush=True)
            if not select.select([stream], [], [], 0.1)[0]:
                continue
            chunk = stream.read1(8192)
            if not chunk:
                return False, pending
            pending += chunk
            while b"\n" in pending:
                line, pending = pending.split(b"\n", 1)
                if line.rstrip(b"\r") == b"[agent-vm-ready]":
                    if not show_intro:
                        return True, pending
                    network = "TCP и DNS через прокси 127.0.0.1:2080" if proxied else "выход в интернет отключён"
                    project = plain_text(repr(str(workspace)))
                    display = "  Экран      отдельное окно VM\n" if gui else ""
                    print(
                        f"{clear_line}✓ Agent VM готова за {elapsed:.1f} с\n"
                        f"  Проект     {project} → /workspace (чтение и запись)\n"
                        f"  Сеть       {network}\n"
                        f"{display}"
                        "  Данные     домашняя папка гостя и /work/data сохраняются\n"
                        "  Изоляция   процесс без root; диски и домашняя папка хоста закрыты\n",
                        file=sys.stderr, flush=True,
                    )
                    return True, pending
                if line.strip():
                    print((clear_line if show_intro else "") + plain_text(line.decode("utf-8", errors="replace")),
                          file=sys.stderr, flush=True)
            if len(pending) > 8192:
                print((clear_line if show_intro else "") + plain_text(pending.decode("utf-8", errors="replace")),
                      file=sys.stderr, flush=True)
                pending = b""
    finally:
        if show_intro:
            print(clear_line, end="", file=sys.stderr, flush=True)


def copy_output(stream, interactive, initial=b""):
    decoder = codecs.getincrementaldecoder("utf-8")(errors="replace")
    terminal = TerminalOutput(interactive)
    if initial:
        sys.stdout.write(terminal.filter(decoder.decode(initial)))
        sys.stdout.flush()
    while True:
        chunk = stream.read1(8192)
        sys.stdout.write(terminal.filter(decoder.decode(chunk, final=not chunk)))
        sys.stdout.flush()
        if not chunk:
            break


def main():
    parser = argparse.ArgumentParser(
        prog="fingerprint-sandbox", description="Run a command in a disposable or project-scoped QEMU guest."
    )
    for option in ("qemu", "bwrap", "start-network", "kernel", "initrd", "viewer", "gui-initrd"):
        parser.add_argument("--" + option, required=True, help=argparse.SUPPRESS)
    parser.add_argument("--agent", action="store_true", help="share the current project, persist the guest and use the host proxy")
    parser.add_argument("--offline", action="store_true", help="start agent mode with no internet access")
    parser.add_argument("--gui", action="store_true", help="open a private window for graphical applications")
    parser.add_argument("--file", action="store_true", help="copy the executable file into the guest")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if args.command[:1] == ["--"]:
        args.command.pop(0)
    args.interactive = args.agent and not args.gui and sys.stdin.isatty() and sys.stdout.isatty()
    args.show_intro = args.agent and sys.stderr.isatty()
    args.terminal_size = os.get_terminal_size() if args.interactive else os.terminal_size((80, 24))
    if not args.command and not args.file:
        if args.gui:
            args.command = ["xterm", "-fa", "DejaVu Sans Mono", "-e", "/bin/zsh", "-i"]
        elif args.interactive:
            args.command = ["zsh", "-i"]
    if not args.command or not args.command[0] or args.command[0].startswith("-"):
        parser.error("specify an executable after --")
    if args.agent and os.getuid() == 0:
        parser.error("run agent mode as a regular user")
    if args.offline and not args.agent:
        parser.error("--offline applies to --agent")
    if args.gui and not args.agent:
        parser.error("--gui applies to --agent")
    try:
        with ExitStack() as stack:
            workdir = Path(stack.enter_context(
                tempfile.TemporaryDirectory(prefix="fingerprint-sandbox-", dir="/tmp")
            ))
            workspace = Path.cwd()
            if args.agent:
                if workdir.is_relative_to(workspace):
                    raise ValueError("the workspace contains VM runtime files; run from the project directory")
                if args.show_intro:
                    print("Agent VM · подготовка проекта и диска…", file=sys.stderr, flush=True)
                if not args.offline:
                    stack.enter_context(proxy_relay(workdir))
                disk = stack.enter_context(persistent_disk(workspace))
            else:
                disk = workdir / "disk.raw"
                make_guest_disk(disk, 64)
            make_guest_initrd(args, workdir)
            return run_guest(args, workdir, workspace, disk)
    except KeyboardInterrupt:
        return 130
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"fingerprint-sandbox: {error}", file=sys.stderr)
        return 125


if __name__ == "__main__":
    sys.exit(main())

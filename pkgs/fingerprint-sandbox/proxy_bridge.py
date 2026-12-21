from contextlib import contextmanager, suppress
import ipaddress
import select
import socket
import socketserver
from threading import BoundedSemaphore, Thread


def read_headers(stream):
    buffer = bytearray()
    while len(buffer) < 16384:
        chunk = stream.recv(4096)
        if not chunk:
            break
        buffer.extend(chunk)
        headers, marker, tail = buffer.partition(b"\r\n\r\n")
        if marker and len(headers) < 16384:
            return headers.split(b"\r\n", 1)[0], tail
    raise ValueError("invalid or oversized HTTP headers")


def connect_target(request):
    method, authority, version = request.decode("ascii").split()
    if method != "CONNECT" or version not in {"HTTP/1.0", "HTTP/1.1"}:
        raise ValueError("only HTTP CONNECT is accepted")
    host, _, port = authority.rpartition(":")
    ip = ipaddress.IPv4Address(host)
    if not ip.is_global or ip.is_multicast or not port.isdecimal() or not 1 <= int(port) <= 65535:
        raise ValueError("only public IPv4 TCP destinations are accepted")
    return f"{ip}:{int(port)}"


def relay_streams(client, upstream):
    peers = {client: upstream, upstream: client}
    readers = list(peers)
    while readers:
        readable, _, _ = select.select(readers, [], [])
        for stream in readable:
            data = stream.recv(65536)
            if data:
                peers[stream].sendall(data)
            else:
                peers[stream].shutdown(socket.SHUT_WR)
                readers.remove(stream)


class ConnectHandler(socketserver.BaseRequestHandler):
    def handle(self):
        client = self.request
        client.settimeout(10)
        try:
            request, client_tail = read_headers(client)
            target = connect_target(request)
        except (ValueError, OSError):
            self.reject(403, "Forbidden")
            return
        try:
            with socket.create_connection(("127.0.0.1", 2080), timeout=10) as upstream:
                upstream.sendall(f"CONNECT {target} HTTP/1.1\r\nHost: {target}\r\n\r\n".encode("ascii"))
                reply, upstream_tail = read_headers(upstream)
                if reply.split()[1:2] != [b"200"]:
                    self.reject(502, "Host proxy refused CONNECT")
                    return
                with suppress(OSError):
                    client.sendall(b"HTTP/1.1 200 Connection Established\r\n\r\n" + upstream_tail)
                    if client_tail:
                        upstream.sendall(client_tail)
                    relay_streams(client, upstream)
        except (OSError, ValueError):
            self.reject(502, "Host proxy unavailable")

    def reject(self, code, message):
        try:
            self.request.sendall(f"HTTP/1.1 {code} {message}\r\nConnection: close\r\n\r\n".encode("ascii"))
        except OSError:
            pass


class ProxyServer(socketserver.ThreadingUnixStreamServer):
    daemon_threads = True
    request_queue_size = 128

    def __init__(self, path):
        self.slots = BoundedSemaphore(128)
        super().__init__(path, ConnectHandler)

    def verify_request(self, request, client_address):
        return self.slots.acquire(blocking=False)

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.slots.release()


@contextmanager
def proxy_relay(workdir):
    try:
        with socket.create_connection(("127.0.0.1", 2080), timeout=3):
            pass
    except OSError as error:
        raise ValueError("the host proxy at 127.0.0.1:2080 is unavailable") from error

    path = workdir / "proxy.sock"
    with ProxyServer(str(path)) as server:
        path.chmod(0o600)
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield
        finally:
            server.shutdown()
            thread.join()

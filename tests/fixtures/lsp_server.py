"""A local LSP protocol peer for deterministic client restart tests."""
import json
import sys

def send(message):
    data = json.dumps(message).encode("utf-8")
    sys.stdout.buffer.write(f"Content-Length: {len(data)}\r\n\r\n".encode() + data)
    sys.stdout.buffer.flush()

while True:
    header = sys.stdin.buffer.readline()
    if not header:
        break
    if not header.lower().startswith(b"content-length:"):
        continue
    size = int(header.split(b":", 1)[1])
    while sys.stdin.buffer.readline().strip():
        pass
    request = json.loads(sys.stdin.buffer.read(size))
    method = request.get("method")
    if method == "exit":
        break
    if "id" not in request:
        continue
    result = None
    if method == "initialize":
        result = {"capabilities": {"textDocumentSync": 1}}
    send({"jsonrpc": "2.0", "id": request["id"], "result": result})

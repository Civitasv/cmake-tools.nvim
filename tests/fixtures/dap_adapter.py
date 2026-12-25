"""Minimal deterministic DAP peer for integration tests, not a real debugger."""
import json
import sys

sequence = 0

def send(message):
    global sequence
    sequence += 1
    message["seq"] = sequence
    data = json.dumps(message).encode("utf-8")
    sys.stdout.buffer.write(f"Content-Length: {len(data)}\r\n\r\n".encode() + data)
    sys.stdout.buffer.flush()

while True:
    header = sys.stdin.buffer.readline()
    if not header:
        break
    if not header.lower().startswith(b"content-length:"):
        continue
    length = int(header.split(b":", 1)[1])
    while sys.stdin.buffer.readline().strip():
        pass
    request = json.loads(sys.stdin.buffer.read(length))
    command = request["command"]
    response = {
        "type": "response",
        "request_seq": request["seq"],
        "command": command,
        "success": True,
        "body": {},
    }
    if command == "initialize":
        response["body"] = {"supportsConfigurationDoneRequest": True}
    if command == "launch":
        with open(sys.argv[1], "w", encoding="utf-8") as stream:
            json.dump(request["arguments"], stream)
    send(response)
    if command == "launch":
        send({"type": "event", "event": "initialized"})
    if command == "configurationDone":
        send({"type": "event", "event": "terminated"})
    if command == "disconnect":
        break

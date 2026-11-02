"""کشف V380 با پیام فقط‌خواندنی برگرفته از V380Decoder/src/DeviceDiscovery.cs."""
import json
import pathlib
import socket
import time

results = {}
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
    client.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    client.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    client.bind(("0.0.0.0", 10009))
    client.settimeout(0.5)
    for attempt in range(5):
        client.sendto(b"NVDEVSEARCH^100", ("192.168.1.255", 10008))
        until = time.monotonic() + 1
        while time.monotonic() < until:
            try:
                payload, source = client.recvfrom(8192)
            except socket.timeout:
                continue
            parts = payload.decode("ascii", errors="replace").split("^")
            if len(parts) >= 13 and parts[0] == "NVDEVRESULT":
                results[source[0]] = {"source_ip": source[0], "mac": parts[2],
                    "reported_ip": parts[3], "subnet": parts[4], "gateway": parts[5],
                    "device_id": parts[12]}
output = pathlib.Path(__file__).resolve().parents[1] / "reports" / "v380-discovery.json"
output.write_text(json.dumps(list(results.values()), indent=2), encoding="utf-8")
print(output.read_text(encoding="utf-8"))

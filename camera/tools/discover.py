"""کشف سرویس‌های دوربین در شبکهٔ محلی، بدون تغییر تنظیمات دستگاه‌ها."""
import argparse
import concurrent.futures
import datetime
import ipaddress
import json
import pathlib
import socket

PORTS = (80, 443, 554, 8554, 8899, 8800, 8080, 34567)

def inspect(address):
    found = []
    for port in PORTS:
        try:
            with socket.create_connection((str(address), port), timeout=0.4) as connection:
                found.append(port)
        except OSError:
            pass
    return {"ip": str(address), "open_tcp_ports": found} if found else None

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--subnet", required=True)
    parser.add_argument("--output", default="reports/discovery.json")
    args = parser.parse_args()
    network = ipaddress.ip_network(args.subnet)
    # جلوگیری از پیمایش شبکه‌های عمومی یا محدوده‌های بیش‌ازحد بزرگ
    if not network.is_private or network.num_addresses > 256:
        parser.error("فقط یک شبکهٔ خصوصی حداکثر /24 مجاز است")
    with concurrent.futures.ThreadPoolExecutor(max_workers=48) as pool:
        devices = [item for item in pool.map(inspect, network.hosts()) if item]
    result = {"timestamp": datetime.datetime.now().astimezone().isoformat(),
              "subnet": str(network), "devices": devices,
              "note": "پورت باز به‌تنهایی هویت دوربین را ثابت نمی‌کند؛ UDP بررسی نشده است."}
    output = pathlib.Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(result, ensure_ascii=True, indent=2))

if __name__ == "__main__":
    main()

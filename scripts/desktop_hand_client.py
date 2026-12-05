#!/usr/bin/env python3
"""Drive the Desktop Hand server from the AI agent's machine.

Keeps a persistent SSH tunnel to the hand server on the Windows PC's
localhost:8765, exposed locally at 127.0.0.1:18765, and sends it HTTP
requests with the shared token.

Configuration (environment variables):
  DESKTOP_HAND_SSH        ssh target, e.g. "you@100.x.y.z" (required)
  DESKTOP_HAND_KEY        ssh private key (default ~/.ssh/id_ed25519)
  DESKTOP_HAND_PROXYCMD   optional ssh ProxyCommand (for hosts reachable
                          only through an HTTP CONNECT proxy)
  DESKTOP_HAND_REMOTE_DIR install dir on the PC (default C:\\DesktopHand),
                          used once to fetch token.txt via ssh
  DESKTOP_HAND_LOCAL_PORT local tunnel port (default 18765)

Usage:
  desktop_hand_client.py ping
  desktop_hand_client.py shot [width] [jpg|png]     # default 1280 jpg
  desktop_hand_client.py act '<actions-json>'       # [{"type":"screenshot"}]
  desktop_hand_client.py uia '<json>'               # {"foreground":true}
"""
import base64
import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

SSH = os.environ.get("DESKTOP_HAND_SSH", "")
KEY = os.environ.get("DESKTOP_HAND_KEY", str(Path.home() / ".ssh" / "id_ed25519"))
PROXYCMD = os.environ.get("DESKTOP_HAND_PROXYCMD", "")
REMOTE_DIR = os.environ.get("DESKTOP_HAND_REMOTE_DIR", r"C:\DesktopHand")
LOCAL_PORT = os.environ.get("DESKTOP_HAND_LOCAL_PORT", "18765")
LOCAL = f"http://127.0.0.1:{LOCAL_PORT}"
PIDFILE = Path(f"/tmp/desktop-hand-tunnel-{LOCAL_PORT}.pid")
TOKEN_FILE = Path.home() / ".desktop-hand-token"


def ssh_base():
    cmd = ["ssh", "-i", KEY, "-o", "IdentitiesOnly=yes",
           "-o", "StrictHostKeyChecking=accept-new", "-o", "ConnectTimeout=30"]
    if PROXYCMD:
        cmd += ["-o", f"ProxyCommand={PROXYCMD}"]
    return cmd


def get_token():
    """Read the cached token; fetch it from the PC via ssh if absent."""
    if TOKEN_FILE.exists():
        t = TOKEN_FILE.read_text().strip()
        if t:
            return t
    if not SSH:
        raise SystemExit("desktop-hand: set DESKTOP_HAND_SSH first")
    r = subprocess.run(
        ssh_base() + [SSH, "powershell", "-NoProfile", "-Command",
                      f"[IO.File]::ReadAllText('{REMOTE_DIR}\\token.txt')"],
        capture_output=True, timeout=60)
    t = (r.stdout or b"").decode("utf-8", "replace").strip()
    if not t:
        raise SystemExit("desktop-hand: could not obtain auth token from PC")
    TOKEN_FILE.write_text(t)
    TOKEN_FILE.chmod(0o600)
    return t


def tunnel_alive():
    try:
        with urllib.request.urlopen(LOCAL + "/ping", timeout=3) as r:
            return json.loads(r.read()).get("ok") is True
    except Exception:
        return False


def start_tunnel():
    if not SSH:
        raise SystemExit("desktop-hand: set DESKTOP_HAND_SSH first")
    cmd = ssh_base() + ["-o", "ExitOnForwardFailure=yes",
                        "-N", "-L", f"{LOCAL_PORT}:127.0.0.1:8765", SSH]
    p = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    PIDFILE.write_text(str(p.pid))
    for _ in range(20):
        if tunnel_alive():
            return True
        time.sleep(1)
    return False


def ensure_tunnel():
    if tunnel_alive():
        return True
    if PIDFILE.exists():
        try:
            os.kill(int(PIDFILE.read_text().strip()), 9)
        except Exception:
            pass
    return start_tunnel()


def req(method, path, body=None, timeout=120):
    data = None
    headers = {}
    if not path.startswith("/ping"):
        headers["X-Hand-Token"] = get_token()
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    r = urllib.request.Request(LOCAL + path, data=data, headers=headers, method=method)
    with urllib.request.urlopen(r, timeout=timeout) as resp:
        return resp.headers.get_content_type(), resp.read()


def main():
    if not ensure_tunnel():
        print("TUNNEL_FAIL: cannot reach desktop hand server via SSH tunnel")
        return 1
    cmd = sys.argv[1] if len(sys.argv) > 1 else "ping"
    t0 = time.time()
    if cmd == "ping":
        ct, raw = req("GET", "/ping")
        print(raw.decode("utf-8", "replace"), f"({time.time()-t0:.1f}s)")
    elif cmd == "shot":
        width = sys.argv[2] if len(sys.argv) > 2 else "1280"
        fmt = sys.argv[3] if len(sys.argv) > 3 else "jpg"
        ct, raw = req("GET", f"/shot?width={width}&format={fmt}&quality=70", timeout=60)
        ext = "png" if fmt == "png" else "jpg"
        dest = Path.cwd() / f"hand-shot-{int(time.time())}.{ext}"
        dest.write_bytes(raw)
        print("SHOT", dest, f"{len(raw)} bytes ({time.time()-t0:.1f}s)")
    elif cmd == "act":
        actions = json.loads(sys.argv[2])
        ct, raw = req("POST", "/act", {"actions": actions})
        res = json.loads(raw)
        if res.get("shot_b64"):
            dest = Path.cwd() / f"hand-shot-{int(time.time())}.jpg"
            dest.write_bytes(base64.b64decode(res.pop("shot_b64")))
            res["shot_file"] = str(dest)
        print(json.dumps(res, ensure_ascii=False, indent=1), f"({time.time()-t0:.1f}s)")
    elif cmd == "uia":
        body = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {"foreground": True}
        ct, raw = req("POST", "/uia", body)
        print(raw.decode("utf-8", "replace")[:12000], f"({time.time()-t0:.1f}s)")
    else:
        print("unknown command", cmd)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())

"""Make the one-time "remote pairing" file that an on-phone renewal tool needs.

Why: a free Apple ID signature lasts 7 days. An on-phone tool (SideStore) can renew it without a
computer, but only if it can talk to the phone's own install service, and for that it needs a pairing
that was made once from a computer. This script makes that pairing with pymobiledevice3, which is
already used by the other tools here, so no extra program has to be installed on the PC.

What happens:
  1. A tunnel to the phone must be open (elevated shell):
        python -m pymobiledevice3 lockdown start-tunnel --script-mode      -> prints HOST PORT
  2. python tools/phone_pairing.py --rsd HOST PORT --out <folder outside the repo>
     The phone shows "Trust This Computer?": a person taps Trust and types the passcode.
  3. The script writes <folder>/rp_pairing_file.plist: an XML property list with the host's key pair,
     the host identifier and (when the phone sent one) the phone's 16-byte identity key.
  4. With --push <bundle id> it also copies the file into that app's Documents folder on the phone,
     where the Files app shows it under "On My iPhone".

The file is a private key for talking to this one phone. Keep it out of the repo (the script refuses
to write inside it) and delete it from the PC once it is on the phone.

  python tools/phone_pairing.py --rsd HOST PORT --out C:/somewhere/private
  python tools/phone_pairing.py --rsd HOST PORT --out C:/somewhere/private --push <bundle id of the tool>
  python tools/phone_pairing.py --convert-only --out C:/somewhere/private      # reuse an existing record
"""
from __future__ import annotations

import argparse
import asyncio
import os
import plistlib
import subprocess
import sys
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
OUT_NAME = "rp_pairing_file.plist"
SERVICE = "com.apple.internal.dt.coredevice.untrusted.tunnelservice"


def refuse_inside_repo(folder: Path) -> None:
    resolved = folder.resolve()
    if resolved == ROOT or ROOT in resolved.parents:
        raise SystemExit("The pairing file is a private key: choose a folder outside the project.")


async def pair(host: str, port: int) -> str:
    """Pair with the phone behind the tunnel and return its identifier. Needs a tap on the phone."""
    from pymobiledevice3.remote.remote_service_discovery import RemoteServiceDiscoveryService
    from pymobiledevice3.remote.tunnel_service import create_core_device_tunnel_service_using_rsd

    rsd = RemoteServiceDiscoveryService((host, port))
    await rsd.connect()
    try:
        names = list((rsd.peer_info or {}).get("Services", {}))
        if names and SERVICE not in names:
            raise SystemExit("This tunnel does not offer the pairing service (" + SERVICE + ").")
        print("Asking the phone. Tap Trust on the phone and type its passcode if it asks...", flush=True)
        service = await create_core_device_tunnel_service_using_rsd(rsd, autopair=True)
        try:
            return str(service.remote_identifier)
        finally:
            await service.close()
    finally:
        await rsd.close()


def newest_record(identifier: str | None) -> tuple[str, dict[str, Any]]:
    """The remote pairing record pymobiledevice3 keeps for the phone: (phone identifier, record)."""
    from pymobiledevice3.common import get_home_folder

    folder = Path(get_home_folder())
    records = sorted(folder.glob("remote_*.plist"), key=lambda p: p.stat().st_mtime, reverse=True)
    if identifier:
        records = [p for p in records if identifier in p.name]
    if not records:
        raise SystemExit("No remote pairing record was found. Run without --convert-only first.")
    path = records[0]
    return path.stem[len("remote_"):], plistlib.loads(path.read_bytes())


def to_pairing_file(record: dict[str, Any]) -> bytes:
    """The record in the form the on-phone tools read: a text property list with these keys."""
    from pymobiledevice3.pair_records import generate_host_id

    private_key, public_key = record.get("private_key"), record.get("public_key")
    if not (isinstance(private_key, bytes) and len(private_key) == 32
            and isinstance(public_key, bytes) and len(public_key) == 32):
        raise SystemExit("The record does not hold a 32-byte key pair: it cannot be converted.")
    out: dict[str, Any] = {
        "public_key": public_key,
        "private_key": private_key,
        "identifier": str(record.get("host_identifier") or generate_host_id()),
    }
    alt_irk = record.get("peer_alt_irk")
    if isinstance(alt_irk, bytes) and len(alt_irk) == 16:
        out["alt_irk"] = alt_irk
    return plistlib.dumps(out, fmt=plistlib.FMT_XML, sort_keys=True)


def push(bundle: str, local: Path) -> bool:
    env = dict(os.environ, MSYS_NO_PATHCONV="1", PYTHONUTF8="1")
    done = subprocess.run([sys.executable, "-m", "pymobiledevice3", "apps", "push", bundle, str(local),
                           "/Documents/" + local.name], capture_output=True, text=True, encoding="utf-8",
                          errors="replace", env=env, timeout=120)
    return done.returncode == 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Make the remote pairing file for an on-phone renewal tool.")
    parser.add_argument("--rsd", nargs=2, metavar=("HOST", "PORT"), help="the tunnel's address")
    parser.add_argument("--out", type=Path, required=True, help="a folder outside the project")
    parser.add_argument("--push", metavar="BUNDLE", help="also copy the file into this app's Documents")
    parser.add_argument("--convert-only", action="store_true", help="do not pair, convert the newest record")
    args = parser.parse_args()

    refuse_inside_repo(args.out)
    identifier: str | None = None
    if not args.convert_only:
        if not args.rsd:
            parser.error("--rsd HOST PORT is needed unless --convert-only is given")
        identifier = asyncio.run(pair(args.rsd[0], int(args.rsd[1])))
        print("Paired.")

    _, record = newest_record(identifier)
    data = to_pairing_file(record)
    args.out.mkdir(parents=True, exist_ok=True)
    target = args.out / OUT_NAME
    target.write_bytes(data)
    has_irk = b"alt_irk" in data
    print(f"Wrote {target.name} ({len(data)} bytes, identity key {'included' if has_irk else 'not sent by the phone'}).")

    if args.push:
        ok = push(args.push, target)
        print("Copied into the app's Documents folder on the phone." if ok
              else "Could not copy it to the phone: is the app installed and the phone unlocked?")
        return 0 if ok else 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

"""Make the one-time "remote pairing" file that an on-phone renewal tool needs.

Why: a free Apple ID signature lasts 7 days. An on-phone tool (SideStore) can renew it without a
computer, but only if it can talk to the phone's own install service, and for that it needs a pairing
that was made once from a computer. This script makes that pairing with pymobiledevice3, which the
other tools here already use, so no extra program has to be installed on the PC.

What happens:
  1. The phone is on the cable, unlocked, and already trusts this PC.
  2. python tools/phone_pairing.py --out <folder outside the repo>
     pairs through the phone's `com.apple.dt.remotepairingdeviced.lockdown` service. Because the cable
     connection is already trusted, the phone shows no question. The pairing is then checked once.
  3. The script writes <folder>/PairingFile_RemoteRP.plist: a text property list with `public_key`,
     `private_key` (the host's Ed25519 pair), `identifier` (the host identifier the phone stored the
     key under) and, when the phone sent one, `alt_irk` (its 16-byte identity key). These are the
     keys SideStore's parser asks for (minimuxer, `Common/PairingFile.swift`: the first three).
  4. With --push <bundle id> it also copies the file into that app's Documents folder on the phone,
     where the Files app shows it under "On My iPhone". A fresh SideStore still asks for the file once:
     pick it there (it accepts .plist, .xml, .mobiledevicepairing).

The older way, when the service of step 2 is missing: open a tunnel in an elevated shell
(`python -m pymobiledevice3 lockdown start-tunnel --script-mode` prints HOST PORT) and pass
`--rsd HOST PORT`. The phone then asks "Trust This Computer?" and a person answers.

The file is a private key for talking to this one phone. Keep it out of the repo (the script refuses
to write inside it) and delete it from the PC once it is on the phone.

A check worth two minutes before any setting up on the phone: `--check-network` verifies the saved
pairing over the phone's network pairing service (PC and phone on the same Wi-Fi, phone unlocked). That
is the door an on-phone tool knocks on through its loopback tunnel, with the same key. A pairing the
phone refuses there will be refused on the phone too; one it accepts leaves only the tunnel to prove.
It never pairs anew, so the phone asks nothing. Exit 0 accepted, 1 refused, 2 the phone was not reached.

  python tools/phone_pairing.py --out C:/somewhere/private
  python tools/phone_pairing.py --out C:/somewhere/private --push <bundle id of the tool>
  python tools/phone_pairing.py --out C:/somewhere/private --convert-only     # reuse the saved record
  python tools/phone_pairing.py --out C:/somewhere/private --rsd HOST PORT    # the older way
  python tools/phone_pairing.py --check-network                               # find the phone by itself
  python tools/phone_pairing.py --check-network 192.168.1.23                  # or give its Wi-Fi address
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
# The name SideStore itself stores a remote pairing under (its AppConstants.Pairing.remotePairingFileName).
OUT_NAME = "PairingFile_RemoteRP.plist"
TUNNEL_SERVICE = "com.apple.internal.dt.coredevice.untrusted.tunnelservice"
# Where a phone's network pairing service listens when it is not found by its announcement.
REMOTE_PAIRING_PORT = 49152
SEARCH_SECONDS = 8.0


def refuse_inside_repo(folder: Path) -> None:
    resolved = folder.resolve()
    if resolved == ROOT or ROOT in resolved.parents:
        raise SystemExit("The pairing file is a private key: choose a folder outside the project.")


def is_verified(service: Any) -> bool:
    """True when pair-verify went through: only then does the service hold session ciphers."""
    return getattr(service, "client_cip", None) is not None


async def pair_over_cable() -> tuple[str, bool]:
    """Pair through lockdown on the cable. Returns (phone identifier, the pairing was verified)."""
    from pymobiledevice3.exceptions import RemotePairingCompletedError
    from pymobiledevice3.lockdown import create_using_usbmux
    from pymobiledevice3.remote.tunnel_service import RemotePairingLockdownService

    lockdown = await create_using_usbmux(connection_type="USB")
    try:
        service = await RemotePairingLockdownService.create(lockdown)
        try:
            try:
                await service.connect(autopair=True)
            except RemotePairingCompletedError:
                pass  # the phone closes the connection once a new pairing is stored
            identifier = str(service.remote_identifier)
        finally:
            await service.close()
        # A second, fresh connection must now pass pair-verify without pairing again.
        check = await RemotePairingLockdownService.create(lockdown)
        try:
            await check.connect(autopair=False)
            return identifier, is_verified(check)
        finally:
            await check.close()
    finally:
        closing = lockdown.close()
        if asyncio.iscoroutine(closing):
            await closing


async def pair_over_tunnel(host: str, port: int) -> tuple[str, bool]:
    """Pair with the phone behind a tunnel. The phone asks for Trust."""
    from pymobiledevice3.remote.remote_service_discovery import RemoteServiceDiscoveryService
    from pymobiledevice3.remote.tunnel_service import create_core_device_tunnel_service_using_rsd

    rsd = RemoteServiceDiscoveryService((host, port))
    await rsd.connect()
    try:
        names = list((rsd.peer_info or {}).get("Services", {}))
        if names and TUNNEL_SERVICE not in names:
            raise SystemExit("This tunnel does not offer the pairing service (" + TUNNEL_SERVICE + ").")
        print("Asking the phone. Tap Trust on the phone and type its passcode if it asks...", flush=True)
        service = await create_core_device_tunnel_service_using_rsd(rsd, autopair=True)
        try:
            return str(service.remote_identifier), is_verified(service)
        finally:
            await service.close()
    finally:
        await rsd.close()


def saved_identifier() -> str | None:
    """The phone identifier of the newest remote pairing record on this PC."""
    from pymobiledevice3.pair_records import iter_remote_pair_records_by_identifier

    newest = max(iter_remote_pair_records_by_identifier(), key=lambda item: item[1].stat().st_mtime, default=None)
    return newest[0] if newest else None


async def verify_at(identifier: str, host: str, port: int) -> bool:
    """Pair-verify at one address with the saved record. Never pairs anew, so the phone asks nothing."""
    from pymobiledevice3.remote.tunnel_service import RemotePairingTunnelService

    service = RemotePairingTunnelService(identifier, host, port)
    try:
        await service.connect(autopair=False)
        return is_verified(service)
    finally:
        await service.close()


async def check_over_network(identifier: str, host: str | None, port: int) -> tuple[str, str]:
    """Check the saved pairing over the phone's network pairing service.

    Returns ("verified" | "refused" | "unseen", a few words on where it was tried).
    """
    if host:
        return ("verified" if await verify_at(identifier, host, port) else "refused"), "at the address given"

    from pymobiledevice3.bonjour import iter_browse_remotepairing
    from pymobiledevice3.remote.tunnel_service import _match_remote_pair_record

    alt_irk = newest_record(identifier).get("peer_alt_irk")
    if not isinstance(alt_irk, bytes):
        return "unseen", "the record has no identity key to recognise the phone by: give its Wi-Fi address"
    reached = False
    answers = iter_browse_remotepairing(timeout=SEARCH_SECONDS)
    try:
        async for answer in answers:
            # The phone proves who it is with a tag made from the identity key it gave when pairing.
            if _match_remote_pair_record(answer, {identifier: alt_irk}) is None:
                continue
            for address in answer.addresses:
                try:
                    if await verify_at(identifier, address.full_ip, answer.port):
                        return "verified", f"found by its announcement, port {answer.port}"
                    reached = True
                except (OSError, asyncio.TimeoutError, asyncio.IncompleteReadError):
                    continue  # one of its addresses that this PC cannot reach: try the next
    finally:
        await answers.aclose()
    if reached:
        return "refused", "found by its announcement"
    return "unseen", "no announcement from the phone on this network: give its Wi-Fi address"


def run_network_check(host: str | None, port: int) -> int:
    identifier = saved_identifier()
    if identifier is None:
        print("No remote pairing record was found on this PC. Pair first (run with --out).")
        return 2
    try:
        outcome, where = asyncio.run(check_over_network(identifier, host, port))
    except SystemExit:
        raise
    except Exception as problem:  # noqa: BLE001 - no route, closed port, timeout: all "not reached"
        print(f"The phone's network pairing port did not answer: {type(problem).__name__}: {str(problem)[:120]}")
        return 2
    words = {
        "verified": "ACCEPTED: the phone took this PC's pairing over its network port",
        "refused": "REFUSED: the phone answered on its network port but did not take the pairing",
        "unseen": "NOT REACHED: the phone was not found",
    }
    print(f"{words[outcome]} ({where}).")
    return {"verified": 0, "refused": 1, "unseen": 2}[outcome]


def newest_record(identifier: str | None) -> dict[str, Any]:
    """The remote pairing record pymobiledevice3 keeps for the phone."""
    from pymobiledevice3.common import get_home_folder

    records = sorted(Path(get_home_folder()).glob("remote_*.plist"), key=lambda p: p.stat().st_mtime, reverse=True)
    if identifier:
        records = [p for p in records if identifier in p.name]
    if not records:
        raise SystemExit("No remote pairing record was found. Run without --convert-only first.")
    return plistlib.loads(records[0].read_bytes())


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
        # The identifier this PC presented when it paired: the phone looks the key up under it.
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
    parser.add_argument("--out", type=Path, help="a folder outside the project (needed unless --check-network)")
    parser.add_argument("--rsd", nargs=2, metavar=("HOST", "PORT"), help="pair through a tunnel instead (Trust tap)")
    parser.add_argument("--push", metavar="BUNDLE", help="also copy the file into this app's Documents")
    parser.add_argument("--convert-only", action="store_true", help="do not pair, convert the saved record")
    parser.add_argument("--check-network", nargs="?", const="", metavar="HOST",
                        help="only check the saved pairing over the phone's network port (HOST: its Wi-Fi address)")
    parser.add_argument("--port", type=int, default=REMOTE_PAIRING_PORT, help="the port to use with HOST")
    args = parser.parse_args()

    if args.check_network is not None:
        return run_network_check(args.check_network or None, args.port)
    if args.out is None:
        parser.error("--out is needed to write the pairing file")
    refuse_inside_repo(args.out)
    identifier: str | None = None
    if not args.convert_only:
        try:
            if args.rsd:
                identifier, verified = asyncio.run(pair_over_tunnel(args.rsd[0], int(args.rsd[1])))
            else:
                identifier, verified = asyncio.run(pair_over_cable())
        except SystemExit:
            raise
        except Exception as problem:  # noqa: BLE001 - every failure here is "the phone did not pair"
            print(f"The phone did not pair: {type(problem).__name__}: {str(problem)[:160]}")
            return 1
        print("Paired, and the pairing was checked." if verified
              else "Paired, but the check did not pass: the file may not work.")

    data = to_pairing_file(newest_record(identifier))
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

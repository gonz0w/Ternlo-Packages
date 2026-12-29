"""Replay reviewed Git snapshots in isolated offline consumers."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
work = root / ".work"
old = work / "validation-baseline"
parser = argparse.ArgumentParser()
parser.add_argument("--prepare", action="store_true", help="extract the original CLI for review")
args = parser.parse_args()
if work.is_symlink():
    raise SystemExit("Expected local workspace")
work.mkdir(exist_ok=True)
reserve = 8 * 1024**2
used = int(subprocess.check_output(["du", "-sk", work]).split()[0]) * 1024
if used + reserve > 256 * 1024**2 or shutil.disk_usage(work).free < reserve:
    raise SystemExit("Insufficient workspace budget")

# Commit, package, version, receipt location. No approval is created here.
baseline = ("e674730ec38eb65c9bf7fdafc95d20cb16a7c613", "validation", "0.1.0", old)
upgrade = ("6128573d6398843892cffc4a92f7ebcd66cced08", "validation", "0.2.0", root)
service = ("690e0fbe31747150174a091978911edc53be6653", "limits", "0.1.0", root / "examples/limits")


def extract(dest, snapshot):
    revision, member, version, _ = snapshot
    prefix = "examples/limits/" if member == "limits" else ""
    files = ["ternlo.json", "ternlo.lock", "src/main.ternlo",
             f"packages/{member}/ternlo.json", f"packages/{member}/src/{member}.ternlo"]
    if prefix:
        files.append("check.exs")
    dest.mkdir()
    for name in files:
        data = subprocess.check_output(["git", "show", f"{revision}:{prefix}{name}"], cwd=root)
        path = dest / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    manifest = json.loads((dest / "ternlo.json").read_text())
    lock = json.loads((dest / "ternlo.lock").read_text())
    packages = lock["packages"]
    if (set(packages) != {manifest["name"], member}
            or packages[member]["version"] != version
            or packages[member]["dependencies"]
            or packages[lock["root"]]["dependencies"] != {member: version}
            or manifest["allow"] != {member: []}
            or any(p["capabilities"] for p in packages.values())):
        raise SystemExit("Unexpected version, dependencies or grants")


def install(dest, snapshot):
    extract(dest, snapshot)
    receipt = snapshot[3] / "ternlo.approved"
    if (receipt.resolve() != receipt or not receipt.is_file()
            or receipt.stat().st_size != 65):
        raise SystemExit("Expected an unlinked 65-byte approval receipt")
    digest = sha256((dest / "ternlo.lock").read_bytes()).hexdigest()
    with receipt.open("rb") as stream:
        approved = stream.read(66)
    if approved != (digest + "\n").encode():
        raise SystemExit("Approval does not match the historical lock")
    (dest / "ternlo.approved").write_bytes(approved)
    for command in (["pkg", "verify", "."], ["test", "."], ["build", "--out", "build", "."],
                    ["verify", ".", "build"]):
        subprocess.run(["ternlo", *command], cwd=dest, check=True)
    if snapshot == service:
        subprocess.run(["elixir", "-pa", "build", "check.exs"], cwd=dest, check=True)
    else:
        subprocess.run(["erl", "-noshell", "-pa", "build", "-eval",
                        "true = 'example.main':main(), halt(0)."], cwd=dest, check=True)
    return sha256((dest / "ternlo.lock").read_bytes()).digest()


if args.prepare:
    extract(old, baseline)
    raise SystemExit(0)
if len(list(work.glob("upgrade-*"))) >= 2:
    raise SystemExit("Review retained upgrade runs before continuing")
run = Path(tempfile.mkdtemp(prefix="upgrade-", dir=work))
print("Retaining", run.name, flush=True)
original = install(run / "before", baseline)
unchanged = install(run / "service", service)
candidate = run / "after"
if install(candidate, upgrade) == original:
    raise SystemExit("Expected a different upgraded lock")
path = candidate / "ternlo.json"
saved = path.read_bytes()
try:
    manifest = json.loads(saved)
    manifest["dependencies"]["validation"] = "0.1.0"
    path.write_text(json.dumps(manifest))
    check = subprocess.run(["ternlo", "pkg", "verify", "."], cwd=candidate,
                           text=True, capture_output=True)
    if check.returncode != 1 or "unsatisfied dependency validation" not in check.stdout + check.stderr:
        raise SystemExit("Expected incompatible range rejection")
finally:
    path.write_bytes(saved)
if install(run / "restored", baseline) != original or install(run / "service-again", service) != unchanged:
    raise SystemExit("Unexpected rollback or service lock")
print("Upgrade, incompatible range, rollback and unchanged service verified")

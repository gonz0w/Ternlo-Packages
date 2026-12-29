"""Exercise a fresh, reviewed CLI workspace without resolving or approving."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
work = root / ".work"
work.mkdir(exist_ok=True)
reserve = 16 * 1024**2
used = int(subprocess.check_output(["du", "-sk", work]).split()[0]) * 1024
if used + reserve > 256 * 1024**2 or shutil.disk_usage(work).free < reserve:
    raise SystemExit("Insufficient workspace budget or free space")
if len(list(work.glob("validation-*"))) >= 2:
    raise SystemExit("Review retained validation runs before starting another")

lock = json.loads((root / "ternlo.lock").read_text())
packages = lock["packages"]
if (set(packages) != {"validation_cli", "validation"}
        or packages["validation"]["dependencies"]
        or any(p["capabilities"] for p in packages.values())
        or lock["stdlib"]["web"] or lock["web_inputs"]):
    raise SystemExit("Unexpected dependencies, grants or Web inputs")

run = Path(tempfile.mkdtemp(prefix="validation-", dir=work))
print(f"Retaining {run.name} for review", flush=True)
consumer = run / "consumer"
for folder in ("src", "packages/validation"):
    shutil.copytree(root / folder, consumer / folder)
for name in ("ternlo.json", "ternlo.lock", "ternlo.approved"):
    shutil.copyfile(root / name, consumer / name)


def check(*args):
    subprocess.run(args, cwd=run, check=True)


check("ternlo", "pkg", "verify", "consumer")
check("ternlo", "test", "consumer")
check("ternlo", "build", "--out", "build", "consumer")
check("ternlo", "verify", "consumer", "build")
check("erl", "-noshell", "-pa", "build", "-eval", "true = 'example.main':main(), halt(0).")
print("CLI accepted page 1 and rejected page 0", flush=True)

source = consumer / "packages/validation/src/validation.ternlo"
original = source.read_bytes()
try:
    source.write_bytes(original + b"\n// synthetic dependency drift\n")
    result = subprocess.run(["ternlo", "pkg", "verify", "consumer"], cwd=run,
                            capture_output=True, text=True)
    if result.returncode != 1 or "lock mismatch" not in result.stdout + result.stderr:
        raise SystemExit(f"Expected lock mismatch, got {result}")
    print("Changed package rejected", flush=True)
finally:
    source.write_bytes(original)
check("ternlo", "pkg", "verify", "consumer")

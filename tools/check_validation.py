"""Exercise a fresh, reviewed CLI workspace without resolving or approving."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
work = root / ".work"
if work.is_symlink():
    raise SystemExit("Expected a local .work directory")
work.mkdir(exist_ok=True)
reserve = 16 * 1024**2
used = int(subprocess.check_output(["du", "-sk", work]).split()[0]) * 1024
if used + reserve > 256 * 1024**2 or shutil.disk_usage(work).free < reserve:
    raise SystemExit("Insufficient workspace budget or free space")
if len(list(work.glob("validation-*"))) >= 2:
    raise SystemExit("Review retained validation runs before starting another")

inputs = (
    "ternlo.json", "ternlo.lock", "ternlo.approved", "src/main.ternlo",
    "packages/validation/ternlo.json", "packages/validation/src/validation.ternlo",
)
size = 0
for name in inputs:
    path = root
    for part in Path(name).parts:
        path = path / part
        if path.is_symlink():
            raise SystemExit(f"Linked fixture input: {name}")
    if not path.is_file():
        raise SystemExit(f"Missing regular fixture input: {name}")
    size += path.stat().st_size
if size > 1024**2:
    raise SystemExit("Validation fixture exceeds 1 MiB")


def check_manifests(app, member):
    if app["allow"] != {"validation": []} or app["capabilities"] or member["capabilities"]:
        raise ValueError("Unexpected authority in validation fixture")
    if (app["name"] != "validation_cli" or member["name"] != "validation"
            or app["workspace"] != ["validation"] or member["dependencies"]
            or app["dependencies"] != {"validation": member["version"]}):
        raise ValueError("Expected only the exact local validation dependency")


app = json.loads((root / "ternlo.json").read_text())
library = json.loads((root / "packages/validation/ternlo.json").read_text())
check_manifests(app, library)
lock = json.loads((root / "ternlo.lock").read_text())
packages = lock["packages"]
if (set(packages) != {"validation_cli", "validation"}
        or lock["root"] != app["name"]
        or packages["validation_cli"]["dependencies"] != app["dependencies"]
        or packages["validation"]["origin"] != "workspace"
        or packages["validation"]["dependencies"]
        or any(p["capabilities"] for p in packages.values())
        or lock["stdlib"]["web"] or lock["web_inputs"]):
    raise SystemExit("Unexpected dependencies, grants or Web inputs")

run = Path(tempfile.mkdtemp(prefix="validation-", dir=work))
print(f"Retaining {run.name} for review", flush=True)
consumer = run / "consumer"
for name in inputs:
    (consumer / name).parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(root / name, consumer / name)


def check(*args):
    subprocess.run(args, cwd=run, check=True)


check("ternlo", "pkg", "verify", "consumer")
check("ternlo", "test", "consumer")
check("ternlo", "build", "--out", "build", "consumer")
check("ternlo", "verify", "consumer", "build")
check("erl", "-noshell", "-pa", "build", "-eval", "true = 'example.main':main(), halt(0).")
print("CLI accepted page 1 and rejected page 0", flush=True)


def expect_rejection(path, changed, diagnostic):
    original = path.read_bytes()
    try:
        path.write_bytes(changed)
        result = subprocess.run(["ternlo", "pkg", "verify", "consumer"], cwd=run,
                                capture_output=True, text=True)
        if result.returncode != 1 or diagnostic not in result.stdout + result.stderr:
            raise SystemExit(f"Expected {diagnostic}, got {result}")
        print(f"Rejected as expected: {diagnostic}", flush=True)
    finally:
        path.write_bytes(original)


# An unused allowance can be broader than the actual locked requests.
try:
    check_manifests(dict(app, allow={"validation": ["output"]}), library)
except ValueError as error:
    print(f"Rejected as expected: {error}", flush=True)
else:
    raise SystemExit("Accepted an unused output allowance")

expect_rejection(consumer / "ternlo.approved", b"0" * 64 + b"\n", "review and approve lock")
expect_rejection(consumer / "ternlo.json", json.dumps(dict(app, dependencies={})).encode(),
                 "unreachable workspace or lock entry")
member = consumer / "packages/validation"
source = member / "src/validation.ternlo"
expect_rejection(source, source.read_bytes() + b"\n// synthetic drift\n", "lock mismatch")
manifest = member / "ternlo.json"
package = json.loads(manifest.read_text())
expect_rejection(manifest, json.dumps(dict(package, capabilities=["output"])).encode(),
                 "capability policy denies validation")
expect_rejection(manifest, json.dumps(dict(package, version="0.3.0")).encode(),
                 "unsatisfied dependency validation")
check("ternlo", "pkg", "verify", "consumer")

"""Review existing local builds. Never create a receipt or publish."""
import argparse
import json
import os
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("validation_build", type=Path, help="verified validation build under .work")
args = parser.parse_args()
validation = args.validation_build.resolve()
if not validation.is_relative_to(root / ".work") or not validation.is_dir():
    raise SystemExit("Expected a validation build under .work")

for name in ("validation", "limits", "audit", "permissions", "mail"):
    project = root if name == "validation" else root / "examples" / name
    build = validation if name == "validation" else root / ".work" / name
    member = json.loads((project / "packages" / name / "ternlo.json").read_text())
    manifest = json.loads((project / "ternlo.json").read_text())
    lock = json.loads((project / "ternlo.lock").read_text())
    packages = lock["packages"]
    if (member["name"] != name or member["dependencies"]
            or manifest["workspace"] != [name] or manifest["allow"] != {name: []}
            or manifest["dependencies"] != {name: member["version"]}
            or set(packages) != {manifest["name"], name}
            or packages[name]["version"] != member["version"]
            or any(p["capabilities"] for p in packages.values())):
        raise SystemExit(f"Reassess preview graph for {name}")
    print(name, member["version"], packages[name]["sha256"], flush=True)
    subprocess.run(["ternlo", "pkg", "verify", project], check=True)
    subprocess.run(["ternlo", "test", project], check=True)
    subprocess.run(["ternlo", "verify", project, build], check=True)

# Per-process negative control. Do not modify trusted local files.
invalid = subprocess.run(["ternlo", "pkg", "verify", root], capture_output=True, text=True,
                         env=dict(os.environ, TERNLO_APPROVED_LOCK="0" * 64))
if invalid.returncode != 1 or "lock differs from operator pin" not in invalid.stdout + invalid.stderr:
    raise SystemExit("Expected operator pin rejection")
print("All five preview graphs verified and mismatched operator pin rejected")

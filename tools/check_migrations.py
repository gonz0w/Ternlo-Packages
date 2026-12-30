"""Small disposable PostgreSQL test. Never select a pre-existing cluster."""
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile
import argparse

parser = argparse.ArgumentParser()
parser.add_argument("--outbox", action="store_true")
parser.add_argument("--queries", action="store_true")
args = parser.parse_args()

root = Path(__file__).resolve().parents[1]
sql = root / "examples/migrations"
work = root / ".work"
if work.is_symlink():
    raise SystemExit("Expected a local workspace")
work.mkdir(exist_ok=True)
reserve = 128 * 1024**2
used = int(subprocess.check_output(["du", "-sk", work]).split()[0]) * 1024
if used + reserve > 256 * 1024**2 or shutil.disk_usage(work).free < reserve:
    raise SystemExit("Insufficient space for the test cluster")

env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "PGCONNECT_TIMEOUT": "3"}
bin_dir = Path(subprocess.check_output(["pg_config", "--bindir"], text=True, env=env).strip())
run = Path(tempfile.mkdtemp(dir=work, prefix="pg-"))
data = run / "data"


def command(program, *args, **kwargs):
    return subprocess.run([bin_dir / program, *args], cwd=run, env=env,
                          text=True, timeout=45, **kwargs)


def query(role, *args, target=2, failure=None):
    result = command("psql", "-XAtq", "-h", run, "-U", role, "-d", "postgres",
                     "-v", "ON_ERROR_STOP=1", "-v", f"target={target}", *args,
                     capture_output=True)
    if failure is not None:
        if not result.returncode or failure not in result.stderr + result.stdout:
            raise RuntimeError(f"Expected {failure}: {result.stderr}")
    elif result.returncode:
        raise RuntimeError(result.stderr)
    elif "-f" in args and "schema-ready" not in result.stdout.splitlines():
        raise RuntimeError("Missing schema readiness confirmation")
    return result.stdout.strip()


owner = "fixture_migrator"
app = "fixture_app"
migrate = sql / "migrate.sql"
inspect = sql / "inspect.sql"
try:
    command("initdb", "-D", data, "-U", "fixture_admin", "--auth-local=trust",
            "--auth-host=reject", "--no-locale", "--encoding=UTF8", "--no-sync",
            check=True, stdout=subprocess.DEVNULL)
    command("pg_ctl", "-D", data, "-l", run / "server.log", "-w", "-t", "15",
            "-o", "-h '' -k " + shlex.quote(str(run)) +
            " -c shared_buffers=8MB -c max_connections=8", "start", check=True)
    query("fixture_admin", "-c", """
        CREATE ROLE fixture_migrator LOGIN;
        CREATE ROLE fixture_app LOGIN;
        CREATE SCHEMA fixture AUTHORIZATION fixture_migrator;
        GRANT USAGE ON SCHEMA fixture TO fixture_app;
    """)
    query(app, "-f", inspect, failure="does not exist")
    query(owner, "-f", migrate, target=1)
    query(owner, "-c", "INSERT INTO fixture.items VALUES (1, 'sample')")
    query(app, "-f", inspect, target=1)
    query(app, "-f", migrate, failure="invalid migration role")
    query(app, "-c", "ALTER TABLE fixture.items ADD COLUMN extra text", failure="must be owner")
    print("Empty state, v1 and application role denial passed")

    # Disconnect with the real upgrade still uncommitted.
    pending = migrate.read_text().removesuffix("COMMIT;\n")
    if pending == migrate.read_text():
        raise RuntimeError("Missing migration commit")
    (run / "pending.sql").write_text(pending)
    shutil.copyfile(inspect, run / "inspect.sql")
    query(owner, "-f", run / "pending.sql")
    query(app, "-f", inspect, target=1)
    query(owner, "-f", migrate)
    query(owner, "-f", migrate)
    query(app, "-f", inspect)
    if query(app, "-c", "SELECT title FROM fixture.items WHERE id=1 AND note IS NULL") != "sample":
        raise RuntimeError("Upgrade changed the sample")
    print("Interrupted upgrade rolled back, v2 and repeat preserved data")
    query(owner, "-c", "ALTER TABLE fixture.items ALTER COLUMN title DROP NOT NULL")
    query(app, "-f", inspect, failure="schema-mismatch")
    query(owner, "-f", migrate, failure="schema-mismatch")
    query(owner, "-c", "ALTER TABLE fixture.items ALTER COLUMN title SET NOT NULL")
    query(app, "-f", inspect)
    query(owner, "-c", "GRANT UPDATE ON fixture.revision TO fixture_app")
    query(app, "-f", inspect, failure="schema-mismatch")
    query(owner, "-c", "REVOKE UPDATE ON fixture.revision FROM fixture_app")
    query(app, "-f", inspect)
    query(owner, "-c", "UPDATE fixture.revision SET version=3")
    query(app, "-f", inspect, target=3, failure="schema-mismatch")
    query(owner, "-c", "UPDATE fixture.revision SET version=2")
    query(app, "-f", inspect)
    print("Schema, privilege and version drift rejected and original state restored")
    if args.queries:
        query("fixture_admin", "-c", (root / "examples/data/setup.sql").read_text())
        port = query("fixture_admin", "-c", "SHOW port")
        subprocess.run(["mix", "run", "--no-compile", "--no-start",
                        root / "tools/check_data.exs", run / f".s.PGSQL.{port}"],
                       cwd=work / "ternlo/compiler", check=True, timeout=30)
    if args.outbox:
        from check_outbox import exercise

        def restart():
            command("pg_ctl", "-D", data, "-l", run / "server.log", "-w", "-t", "15",
                    "-m", "fast", "restart", check=True)

        exercise(query, owner, restart, root)
finally:
    if (data / "postmaster.pid").exists():
        command("pg_ctl", "-D", data, "-w", "-t", "15", "-m", "fast", "stop", check=True)
    print("Disposable cluster KiB:", subprocess.check_output(["du", "-sk", run]).split()[0].decode())
    shutil.rmtree(run)

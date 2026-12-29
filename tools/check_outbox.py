"""Synthetic outbox scenario for the private migration test cluster."""
import subprocess


def exercise(query, owner, restart, root):
    def sql(statement, expected=None):
        actual = query(owner, "-c", statement)
        if expected is not None and actual != expected:
            raise RuntimeError(f"Expected {expected!r}, got {actual!r}")

    sql((root / "examples/jobs/outbox.sql").read_text())
    sql("""
        BEGIN;
        INSERT INTO fixture.items VALUES (2,'rolled back');
        INSERT INTO fixture.outbox(event_id, expires) VALUES (2, 100);
        ROLLBACK;
        BEGIN;
        INSERT INTO fixture.items VALUES (3,'committed');
        INSERT INTO fixture.outbox(event_id, expires) VALUES (3, 100);
        COMMIT;
    """)
    restart()
    sql("SELECT event_id FROM fixture.outbox", "3")
    sql("SELECT * FROM fixture.claim(10)", "3|1")
    sql("SELECT * FROM fixture.claim(10)", "")
    transport = """
    m = :"packages.mail"
    "retry" = m.deliver(3, "Account notice", "sample", fn _, _, _ -> "temporary" end)
    IO.write("retry")
    """

    def send(code, expected):
        result = subprocess.run(["elixir", "-pa", ".work/mail", "-e", code],
                                cwd=root, check=True, capture_output=True, text=True, timeout=10)
        if result.stdout != expected:
            raise RuntimeError("Unexpected transport result")
        return result.stdout

    retry = send(transport, "retry")
    sql(f"SELECT fixture.finish(3,1,10, '{retry}')", "pending")
    sql("SELECT * FROM fixture.claim(10)", "")
    sql("SELECT * FROM fixture.claim(11)", "3|2")
    sql("SELECT fixture.finish(3,1,11,'failed')", "")
    accepted = send('m = :"packages.mail"; IO.write(m.deliver(3, "Account notice", "sample", &m.discard/3))',
                    "accepted")
    sql(f"SELECT fixture.finish(3,2,11, '{accepted}')", "accepted")
    sql("INSERT INTO fixture.outbox(event_id, expires) VALUES (3,100) ON CONFLICT DO NOTHING")
    sql("SELECT * FROM fixture.claim(12)", "")
    sql("""
        INSERT INTO fixture.items VALUES (4,'expired'),(5,'retry'),(6,'uncertain');
        INSERT INTO fixture.outbox(event_id, expires) VALUES (4,12),(5,100),(6,100);
    """)
    sql("SELECT * FROM fixture.claim(12)", "5|1")
    sql("SELECT fixture.finish(5,1,12,'retry')", "pending")
    sql("SELECT * FROM fixture.claim(12)", "6|1")
    sql("SELECT fixture.finish(6,1,12,'unknown')", "unknown")
    sql("SELECT * FROM fixture.claim(13)", "5|2")
    sql("SELECT fixture.finish(5,2,13,'retry')", "pending")
    sql("SELECT * FROM fixture.claim(15)", "5|3")
    sql("SELECT fixture.finish(5,3,15,'retry')", "failed")
    sql("SELECT * FROM fixture.claim(16)", "")
    print("Restart, rollback, local retry, replay, expiry, exhaustion and uncertainty passed")

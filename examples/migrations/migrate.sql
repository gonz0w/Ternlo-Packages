-- Explicit operator command. The caller selects version 1 or 2.
BEGIN;
SET LOCAL search_path = pg_catalog;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '5s';
SELECT pg_advisory_xact_lock(451902);
SELECT set_config('fixture.target', :'target', true);

DO $migration$
DECLARE
    wanted integer := current_setting('fixture.target')::integer;
    installed integer;
BEGIN
    IF current_user <> 'fixture_migrator' OR wanted NOT IN (1, 2) THEN
        RAISE EXCEPTION 'invalid migration role or target';
    END IF;
    IF to_regclass('fixture.revision') IS NULL THEN
        CREATE TABLE fixture.revision (singleton boolean PRIMARY KEY CHECK (singleton), version integer NOT NULL);
        CREATE TABLE fixture.items (id bigint PRIMARY KEY, title text NOT NULL);
        INSERT INTO fixture.revision VALUES (true, 1);
        GRANT SELECT ON fixture.revision, fixture.items TO fixture_app;
    END IF;
    SELECT version INTO STRICT installed FROM fixture.revision;
    IF installed NOT IN (1, 2) OR installed > wanted THEN
        RAISE EXCEPTION 'unsupported schema transition';
    END IF;
    IF installed = 1 AND wanted = 2 THEN
        ALTER TABLE fixture.items ADD COLUMN note text;
        UPDATE fixture.revision SET version = 2;
    END IF;
END
$migration$;
\ir inspect.sql
COMMIT;

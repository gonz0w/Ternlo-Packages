-- Read-only readiness probe, also used before a migration commits.
SELECT (
    :'target'::integer IN (1, 2)
    AND (SELECT version FROM fixture.revision WHERE singleton) = :'target'::integer
    AND (SELECT array_agg(attname::text || ':' || atttypid::regtype::text || ':' || attnotnull::text ORDER BY attnum)
         FROM pg_catalog.pg_attribute
         WHERE attrelid = 'fixture.items'::regclass AND attnum > 0 AND NOT attisdropped)
        = CASE WHEN :'target'::integer = 1
               THEN ARRAY['id:bigint:true', 'title:text:true']
               ELSE ARRAY['id:bigint:true', 'title:text:true', 'note:text:false'] END
    AND EXISTS (SELECT FROM pg_catalog.pg_constraint
                WHERE conrelid = 'fixture.items'::regclass AND contype = 'p' AND conkey = ARRAY[1]::smallint[])
    AND has_table_privilege('fixture_app', 'fixture.items', 'SELECT')
    AND NOT has_table_privilege('fixture_app', 'fixture.items', 'INSERT, UPDATE, DELETE, TRUNCATE')
    AND has_table_privilege('fixture_app', 'fixture.revision', 'SELECT')
    AND NOT has_table_privilege('fixture_app', 'fixture.revision', 'INSERT, UPDATE, DELETE, TRUNCATE')
    AND NOT has_any_column_privilege('fixture_app', 'fixture.revision', 'INSERT, UPDATE')
    AND NOT has_any_column_privilege('fixture_app', 'fixture.items', 'INSERT, UPDATE')
    AND NOT has_schema_privilege('fixture_app', 'fixture', 'CREATE')
) AS ready \gset
\if :ready
\echo schema-ready
\else
DO $$ BEGIN RAISE EXCEPTION 'schema-mismatch'; END $$;
\endif

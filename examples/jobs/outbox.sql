-- Local fixture. An event ID identifies one immutable notice for one item.
CREATE TABLE fixture.outbox (
    event_id bigint PRIMARY KEY REFERENCES fixture.items(id),
    state text NOT NULL DEFAULT 'pending'
        CHECK (state IN ('pending','sending','accepted','failed','unknown')),
    attempts integer NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 3),
    due bigint NOT NULL DEFAULT 0,
    expires bigint NOT NULL
);

CREATE FUNCTION fixture.claim(tick bigint) RETURNS TABLE (job bigint, attempt integer) LANGUAGE sql AS $$
    UPDATE fixture.outbox SET state = 'sending', attempts = attempts + 1
    WHERE event_id = (
        SELECT event_id FROM fixture.outbox
        WHERE state = 'pending' AND due <= tick AND tick < expires AND attempts < 3
        ORDER BY due, event_id LIMIT 1 FOR UPDATE SKIP LOCKED
    ) RETURNING event_id, attempts
$$;

CREATE FUNCTION fixture.finish(job bigint, attempt integer, tick bigint, outcome text) RETURNS text LANGUAGE sql AS $$
    UPDATE fixture.outbox SET
        state = CASE
            WHEN outcome = 'accepted' THEN 'accepted'
            WHEN outcome = 'retry' AND attempts < 3 AND tick + attempts < expires THEN 'pending'
            WHEN outcome IN ('retry','failed','invalid') THEN 'failed'
            ELSE 'unknown' END,
        due = tick + attempts
    WHERE event_id = job AND attempts = attempt AND state = 'sending'
    RETURNING state
$$;

REVOKE ALL ON FUNCTION fixture.claim(bigint), fixture.finish(bigint,integer,bigint,text) FROM PUBLIC;

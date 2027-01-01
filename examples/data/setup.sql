CREATE ROLE ternlo_app LOGIN;
CREATE TABLE public.articles (
    site_id bigint, channel_id bigint, slug text, summary text,
    PRIMARY KEY (site_id, channel_id, slug)
);
CREATE TABLE public.submissions (
    site_id bigint, channel_id bigint, id bigint, body text NOT NULL,
    PRIMARY KEY (site_id, channel_id, id)
);
GRANT SELECT ON public.articles TO ternlo_app;
GRANT SELECT, INSERT ON public.submissions TO ternlo_app;
INSERT INTO public.articles VALUES
    (1, 2, 'welcome', NULL), (1, 2, 'intro', 'Hello'),
    (2, 2, 'other', 'Different site'), (1, 3, 'other', 'Different channel');

-- Only the setup role builds these fixed windows. Snapshot 1 is empty.
CREATE TABLE public.page_windows (
    site_id bigint, channel_id bigint, snapshot_id bigint,
    has_cursor bigint, after_tick bigint, after_id bigint, slot bigint,
    posted bigint NOT NULL, id bigint NOT NULL,
    PRIMARY KEY (site_id, channel_id, snapshot_id, has_cursor, after_tick, after_id, slot)
);
WITH source(site, channel, snap, posted, id) AS (VALUES
    (1,2,2,3,7), (1,2,2,4,6),
    (1,2,3,9,2), (1,2,3,-1,5), (1,2,3,9,4), (1,2,3,0,0), (1,2,3,9,3),
    (2,2,3,99,8), (1,3,3,99,9)
), ranked AS (
    SELECT *, row_number() OVER (
        PARTITION BY site, channel, snap ORDER BY posted DESC, id DESC
    ) AS pos FROM source
), boundaries AS (
    SELECT DISTINCT site, channel, snap, 0 AS pos, 0 AS posted, 0 AS id FROM ranked
    UNION ALL
    SELECT site, channel, snap, pos, posted, id FROM ranked WHERE pos % 2 = 0
)
INSERT INTO public.page_windows
SELECT site, channel, snap, CASE WHEN b.pos = 0 THEN 0 ELSE 1 END,
       b.posted, b.id, r.pos - b.pos, r.posted, r.id
FROM boundaries b JOIN ranked r USING (site, channel, snap)
WHERE r.pos BETWEEN b.pos + 1 AND b.pos + 3;
GRANT SELECT ON public.page_windows TO ternlo_app;

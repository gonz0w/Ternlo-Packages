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

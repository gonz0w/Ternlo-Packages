SELECT summary FROM public.articles
WHERE site_id = $1 AND channel_id = $2 AND slug = $3 LIMIT 1

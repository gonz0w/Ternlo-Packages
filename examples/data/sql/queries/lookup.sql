SELECT body FROM public.submissions
WHERE site_id = $1 AND channel_id = $2 AND id = $3 LIMIT 1

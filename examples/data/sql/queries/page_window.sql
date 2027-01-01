SELECT site_id, channel_id, posted, id FROM public.page_windows
WHERE site_id = $1 AND channel_id = $2 AND snapshot_id = $3
AND has_cursor = $4 AND after_tick = $5 AND after_id = $6
ORDER BY slot ASC LIMIT 3

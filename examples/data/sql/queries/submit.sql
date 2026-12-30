INSERT INTO public.submissions (site_id, channel_id, id, body)
VALUES ($1, $2, $3, $4)
ON CONFLICT (site_id, channel_id, id) DO NOTHING RETURNING id

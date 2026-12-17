-- When the person opened their messages after we replied: until then the reply counts as new for them.
ALTER TABLE feedback ADD COLUMN reply_seen_at TIMESTAMPTZ;

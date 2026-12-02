-- Referrers choose whether job seekers see their job title (the company is always shown; admins always see it).
ALTER TABLE referrer_profiles ADD COLUMN show_role_title BOOLEAN NOT NULL DEFAULT TRUE;

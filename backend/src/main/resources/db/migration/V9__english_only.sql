-- The app is English only.
UPDATE users SET locale = 'en';
ALTER TABLE users ALTER COLUMN locale SET DEFAULT 'en';

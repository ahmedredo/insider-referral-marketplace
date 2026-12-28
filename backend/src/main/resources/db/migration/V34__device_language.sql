-- The language each phone's app is in, for its push notifications. App versions that don't send it are in English.
ALTER TABLE device_tokens ADD COLUMN lang VARCHAR(2) NOT NULL DEFAULT 'EN';

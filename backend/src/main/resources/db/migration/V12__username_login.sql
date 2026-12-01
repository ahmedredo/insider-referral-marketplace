-- Accounts sign in with a username + password; email is no longer asked for.
-- Existing accounts get a username from their email ("sara.ali@x.com" -> "sara.ali", "sara.ali2" if taken).
-- Google accounts keep their Google email (it links the Google identity); new password accounts have none.

ALTER TABLE users ADD COLUMN username VARCHAR(30);

DO $$
DECLARE
    r    RECORD;
    base TEXT;
    cand TEXT;
    i    INT;
BEGIN
    FOR r IN SELECT id, email FROM users ORDER BY id LOOP
        base := regexp_replace(lower(split_part(coalesce(r.email, ''), '@', 1)), '[^a-z0-9._]', '', 'g');
        base := left(coalesce(nullif(base, ''), 'user'), 24);
        IF length(base) < 3 THEN base := base || 'user'; END IF;
        cand := base;
        i := 1;
        WHILE EXISTS (SELECT 1 FROM users WHERE username = cand) LOOP
            i := i + 1;
            cand := base || i;
        END LOOP;
        UPDATE users SET username = cand WHERE id = r.id;
    END LOOP;
END $$;

ALTER TABLE users ALTER COLUMN username SET NOT NULL;
ALTER TABLE users ADD CONSTRAINT users_username_key UNIQUE (username);
ALTER TABLE users ALTER COLUMN email DROP NOT NULL;

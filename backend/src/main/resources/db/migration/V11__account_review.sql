-- Every account is reviewed by an admin (name / company / photo match LinkedIn). Existing accounts stay approved;
-- new ones start as PENDING.
ALTER TABLE users ADD COLUMN approval_status VARCHAR(16) NOT NULL DEFAULT 'APPROVED';
ALTER TABLE users ALTER COLUMN approval_status SET DEFAULT 'PENDING';
ALTER TABLE users ADD COLUMN approval_reason VARCHAR(40);
ALTER TABLE users ADD COLUMN approval_note TEXT;
ALTER TABLE users ADD COLUMN approval_decided_at TIMESTAMPTZ;
ALTER TABLE users ADD COLUMN approval_decided_by BIGINT REFERENCES users(id);
CREATE INDEX idx_users_approval ON users(approval_status);

-- Anonymous referrers show a unique nickname ("Ginger Cat") and their own nickname picture.
ALTER TABLE referrer_profiles ADD COLUMN nickname VARCHAR(40);
ALTER TABLE referrer_profiles ADD COLUMN nick_photo_file_id BIGINT REFERENCES files(id);
CREATE UNIQUE INDEX uq_referrer_nickname ON referrer_profiles (lower(nickname)) WHERE nickname IS NOT NULL;

-- Job seekers show their real photo (same as on LinkedIn).
ALTER TABLE candidate_profiles ADD COLUMN photo_file_id BIGINT REFERENCES files(id);

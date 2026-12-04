-- An admin can reject a commission proof (wrong amount, unreadable, not ours): the referrer uploads a new one.
ALTER TABLE commission_dues ADD COLUMN reject_reason TEXT;
ALTER TABLE commission_dues ADD COLUMN rejected_at TIMESTAMPTZ;

-- The main job categories (fields) a person works in, picked at sign-up: the jobs list starts filtered to them.
CREATE TABLE user_categories (
    user_id  BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    field_id BIGINT NOT NULL REFERENCES job_fields(id) ON DELETE CASCADE,
    PRIMARY KEY (user_id, field_id)
);

-- One real photo per person: the job-seeker and referrer profiles share it (the nickname picture stays separate).
UPDATE referrer_profiles rp SET photo_file_id = cp.photo_file_id
  FROM candidate_profiles cp
 WHERE cp.user_id = rp.user_id AND rp.photo_file_id IS NULL AND cp.photo_file_id IS NOT NULL;
UPDATE candidate_profiles cp SET photo_file_id = rp.photo_file_id
  FROM referrer_profiles rp
 WHERE rp.user_id = cp.user_id AND cp.photo_file_id IS NULL AND rp.photo_file_id IS NOT NULL;

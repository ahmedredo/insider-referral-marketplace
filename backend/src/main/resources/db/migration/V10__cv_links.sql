-- CVs are links (e.g. a Google Drive share link), not uploaded files. A job seeker keeps a few, each with a
-- name ("Backend Engineer", "AI"), and picks one per request. The request keeps a copy of the name and link
-- as sent, so later edits don't change what an employee already received.
CREATE TABLE candidate_cvs (
    id         BIGSERIAL PRIMARY KEY,
    user_id    BIGINT        NOT NULL REFERENCES users(id),
    label      VARCHAR(80)   NOT NULL,
    url        VARCHAR(1024) NOT NULL,
    created_at TIMESTAMPTZ   NOT NULL DEFAULT now()
);
CREATE INDEX idx_candidate_cvs_user ON candidate_cvs(user_id);

ALTER TABLE referral_requests ALTER COLUMN cv_file_id DROP NOT NULL;
ALTER TABLE referral_requests ADD COLUMN cv_label VARCHAR(80);
ALTER TABLE referral_requests ADD COLUMN cv_url VARCHAR(1024);

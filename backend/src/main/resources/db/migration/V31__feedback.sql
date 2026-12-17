-- "Report a problem" / "Suggest an improvement" from the app's settings; admins read, reply and close them.
CREATE TABLE feedback (
    id                 BIGSERIAL PRIMARY KEY,
    user_id            BIGINT       NOT NULL REFERENCES users (id),
    kind               VARCHAR(20)  NOT NULL,
    message            TEXT         NOT NULL,
    screenshot_file_id BIGINT       REFERENCES files (id),
    platform           VARCHAR(20),
    status             VARCHAR(20)  NOT NULL DEFAULT 'OPEN',
    reply              TEXT,
    replied_by         BIGINT       REFERENCES users (id),
    created_at         TIMESTAMPTZ  NOT NULL,
    closed_at          TIMESTAMPTZ
);
CREATE INDEX feedback_status_created ON feedback (status, created_at);

-- Chat: edits and deletes (the first version is kept for admins), read positions, grouped notifications.
ALTER TABLE chat_messages ADD COLUMN edited_at TIMESTAMPTZ;
ALTER TABLE chat_messages ADD COLUMN deleted_at TIMESTAMPTZ;
ALTER TABLE chat_messages ADD COLUMN original_body TEXT;
CREATE INDEX idx_chat_messages_request ON chat_messages(request_id, id);

-- How far each party has read each chat (the highest message id they have seen).
CREATE TABLE chat_reads (
    request_id           BIGINT      NOT NULL REFERENCES referral_requests(id),
    user_id              BIGINT      NOT NULL REFERENCES users(id),
    last_read_message_id BIGINT      NOT NULL,
    updated_at           TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (request_id, user_id)
);

-- One unread notification per conversation instead of one per message.
ALTER TABLE notifications ADD COLUMN group_key VARCHAR(64);
CREATE INDEX idx_notifications_group ON notifications(user_id, group_key) WHERE read_at IS NULL;

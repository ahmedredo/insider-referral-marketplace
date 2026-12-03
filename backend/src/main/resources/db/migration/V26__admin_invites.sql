-- Admins sign in with Google. An email becomes an admin when it is in ADMIN_EMAILS (server config) or when an
-- existing admin invites it here; the invite is used on that person's next Google sign-in.
CREATE TABLE admin_invites (
    id               BIGSERIAL PRIMARY KEY,
    email            VARCHAR(255) NOT NULL,
    invited_by       BIGINT       NOT NULL REFERENCES users(id),
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT now(),
    accepted_at      TIMESTAMPTZ,
    accepted_user_id BIGINT       REFERENCES users(id)
);
-- one pending invite per email
CREATE UNIQUE INDEX uq_admin_invite_pending ON admin_invites(lower(email)) WHERE accepted_at IS NULL;

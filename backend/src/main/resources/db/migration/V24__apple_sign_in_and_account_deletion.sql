-- Sign in with Apple: Apple's stable user id ("sub" of the identity token), like google_sub.
ALTER TABLE users ADD COLUMN apple_sub VARCHAR(255) UNIQUE;

-- Account deletion (App Store guideline 5.1.1(v)): the row stays so requests, chats and payments the other side
-- still sees keep their links, but everything that identifies the person is cleared and status becomes DELETED.
ALTER TABLE users ADD COLUMN deleted_at TIMESTAMPTZ;

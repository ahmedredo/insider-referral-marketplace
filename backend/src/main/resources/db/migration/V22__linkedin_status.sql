-- Sign-up has two independent steps, each with its own status:
--   1. email (users.email_verified, already there): confirmed by the emailed link or by Google;
--   2. LinkedIn (users.linkedin_status, new): the profile is added after sign-up and checked with a code.
ALTER TABLE users ADD COLUMN linkedin_status VARCHAR(16) NOT NULL DEFAULT 'NOT_ADDED';

UPDATE users u SET linkedin_status = CASE
    WHEN EXISTS (SELECT 1 FROM verification_requests v WHERE v.user_id = u.id AND v.status = 'APPROVED') THEN 'VERIFIED'
    WHEN EXISTS (SELECT 1 FROM verification_requests v WHERE v.user_id = u.id AND v.status = 'PENDING') THEN 'PENDING'
    ELSE 'UNVERIFIED' END
WHERE u.linkedin_url IS NOT NULL AND u.role <> 'ADMIN';

-- A LinkedIn check on its own has no company or job title (those belong to a referrer's work check).
ALTER TABLE verification_requests ALTER COLUMN company_id DROP NOT NULL;
ALTER TABLE verification_requests ALTER COLUMN role_title DROP NOT NULL;

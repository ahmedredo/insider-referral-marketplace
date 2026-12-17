-- Referred to HR: the job seeker is asked every 7 days "Any news from the company?" (interview / not yet / rejected),
-- for 2 months. An unanswered question locks new requests after 2 days (paid referrals only).
ALTER TABLE referral_requests ADD COLUMN status_check_next_at TIMESTAMPTZ;
ALTER TABLE referral_requests ADD COLUMN status_check_asked_at TIMESTAMPTZ;
ALTER TABLE referral_requests ADD COLUMN status_check_reminded BOOLEAN NOT NULL DEFAULT FALSE;
-- The referrer reported an interview: the job seeker is reminded every 2 days until they answer.
ALTER TABLE referral_requests ADD COLUMN interview_reminded_at TIMESTAMPTZ;

-- The referred step now lasts 2 months, with no "Any news from HR?" extensions for the referrer: drop saved values
-- so the new defaults apply.
DELETE FROM settings WHERE key IN ('request.referredTimeoutDays', 'request.referredMaxDays');

-- Requests already referred: 2 months from the referral (never shorter than today's deadline), and the first
-- question 7 days after the referral, or within the hour for older ones.
WITH referred AS (
    SELECT r.id, MAX(h.created_at) AS at
      FROM referral_requests r
      JOIN request_status_history h ON h.request_id = r.id AND h.to_status = 'REFERRED'
     WHERE r.status = 'REFERRED'
     GROUP BY r.id)
UPDATE referral_requests r
   SET expires_at = GREATEST(COALESCE(r.expires_at, referred.at), referred.at + INTERVAL '60 days'),
       status_check_next_at = GREATEST(referred.at + INTERVAL '7 days', now() + INTERVAL '1 hour')
  FROM referred
 WHERE r.id = referred.id;

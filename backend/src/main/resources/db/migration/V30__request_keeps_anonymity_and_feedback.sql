-- A request remembers that its referrer was anonymous when it was made: going public later doesn't reveal the
-- referrer's name on conversations that started anonymously.
ALTER TABLE referral_requests ADD COLUMN referrer_anonymous BOOLEAN NOT NULL DEFAULT FALSE;
UPDATE referral_requests r SET referrer_anonymous = TRUE
  FROM referrer_profiles p
 WHERE p.user_id = r.referrer_id AND p.display_mode = 'ANONYMOUS';

-- The referrer's written feedback on a rejection, shown on the request itself (it was only in the history).
ALTER TABLE referral_requests ADD COLUMN rejection_feedback TEXT;
UPDATE referral_requests r SET rejection_feedback = h.reason_text
  FROM request_status_history h
 WHERE h.request_id = r.id AND h.to_status = 'REJECTED' AND h.reason_text IS NOT NULL;

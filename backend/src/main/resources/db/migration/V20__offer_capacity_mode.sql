-- How an offer's candidate limit works:
--   TOTAL:     at most N candidates accepted over the offer's life (as before)
--   AT_A_TIME: at most N in progress; marking one as referred frees a spot for the next
-- accepted_count is the number that counts against the limit in that mode.
ALTER TABLE referrer_offers ADD COLUMN capacity_mode VARCHAR(16) NOT NULL DEFAULT 'TOTAL';

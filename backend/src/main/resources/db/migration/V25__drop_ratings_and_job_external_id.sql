-- Ratings and the job ID were removed from the product: drop their table and column.
-- Duplicate open posts are caught by the job link (uq index on company + job link stays).
DROP TABLE IF EXISTS ratings;

DROP INDEX IF EXISTS uq_opp_open_extid;
ALTER TABLE opportunities DROP COLUMN IF EXISTS job_external_id;

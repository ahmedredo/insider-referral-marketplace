-- The job seeker can write in a request's chat only after the referrer sent the first message.
alter table referral_requests add column chat_started_at TIMESTAMPTZ;

update referral_requests r
   set chat_started_at = (select min(m.created_at) from chat_messages m
                           where m.request_id = r.id and m.sender_id = r.referrer_id)
 where exists (select 1 from chat_messages m where m.request_id = r.id and m.sender_id = r.referrer_id);

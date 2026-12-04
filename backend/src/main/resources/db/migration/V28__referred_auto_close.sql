-- Referred requests now close by themselves ("not selected") when no interview is reported within 30 days.
-- Give the ones already waiting their deadline: 30 days after they were referred.
update referral_requests r
set expires_at = coalesce(
        (select max(h.created_at) from request_status_history h where h.request_id = r.id and h.to_status = 'REFERRED'),
        r.updated_at, r.created_at) + interval '30 days'
where r.status = 'REFERRED' and r.expires_at is null;

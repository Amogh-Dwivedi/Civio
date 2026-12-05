begin;
create table if not exists public.admin_accounts(user_id uuid primary key references auth.users(id) on delete cascade);
alter table public.admin_accounts enable row level security;
revoke all on public.admin_accounts from anon,authenticated;
create or replace function public.is_civio_admin() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.admin_accounts a join auth.users u on u.id=a.user_id where a.user_id=auth.uid() and u.email_confirmed_at is not null) $$;
revoke all on function public.is_civio_admin() from public;
grant execute on function public.is_civio_admin() to authenticated;
-- All privileged operations go through this checked RPC. No secret key in browser.
create or replace function public.civio_admin(action text, payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.provider_applications%rowtype; b public.tutor_bookings%rowtype; result jsonb; target uuid; link text;
begin
 if not public.is_civio_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 case action
 when 'applications' then select coalesce(jsonb_agg(to_jsonb(t) order by t.created_at desc),'[]') into result from public.provider_applications t;
 when 'providers' then select coalesce(jsonb_agg(to_jsonb(t)),'[]') into result from public.provider_accounts t;
 when 'listings' then select coalesce(jsonb_agg(to_jsonb(t) order by t.created_at desc),'[]') into result from public.provider_listings t;
 when 'reviews' then select coalesce(jsonb_agg(to_jsonb(t) order by t.created_at desc),'[]') into result from public.service_reviews t;
 when 'bookings' then select coalesce(jsonb_agg(to_jsonb(t) order by t.created_at desc),'[]') into result from public.tutor_bookings t;
 when 'application' then
  select * into strict a from public.provider_applications where id=(payload->>'id')::uuid for update;
  if a.status not in ('pending','reviewing') then raise exception 'Application already decided'; end if;
  if payload->>'status' is null or payload->>'status' not in ('approved','rejected','reviewing') then raise exception 'Invalid decision'; end if;
  if payload->>'status'='approved' then
   if not exists(select 1 from auth.users where id=a.user_id and email_confirmed_at is not null) then raise exception 'Applicant email not verified'; end if;
   insert into public.provider_accounts(user_id,display_name,approved) values(a.user_id,a.full_name,true) on conflict(user_id) do update set approved=true,display_name=excluded.display_name;
  end if;
  update public.provider_applications set status=payload->>'status' where id=a.id;
 when 'provider' then update public.provider_accounts set approved=(payload->>'approved')::boolean where user_id=(payload->>'id')::uuid; if not found then raise exception 'Provider missing'; end if;
 when 'listing' then update public.provider_listings set published=(payload->>'published')::boolean where id=payload->>'id'; if not found then raise exception 'Listing missing'; end if;
 when 'review_delete' then delete from public.provider_replies where service_id=payload->>'service_id' and reviewer_id=(payload->>'user_id')::uuid; delete from public.service_reviews where service_id=payload->>'service_id' and user_id=(payload->>'user_id')::uuid;
 when 'booking' then
  select * into strict b from public.tutor_bookings where id=(payload->>'id')::uuid for update;
  if b.status<>'pending' then raise exception 'Booking already decided'; end if;
  if payload->>'status'='confirmed' then
   link=payload->>'meet_link'; if link is null or link !~ '^https://meet[.]google[.]com/[a-z]{3}-[a-z]{4}-[a-z]{3}$' then raise exception 'Enter a valid Google Meet link'; end if;
   perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(b.tutor_id));
   if exists(select 1 from public.tutor_bookings x where x.tutor_id=b.tutor_id and x.session_date=b.session_date and x.status='confirmed' and x.start_time < b.start_time + b.duration_hours * interval '1 hour' and b.start_time < x.start_time + x.duration_hours * interval '1 hour') then raise exception 'Overlapping confirmed booking'; end if;
   update public.tutor_bookings set status='confirmed',meet_link=link where id=b.id;
  elsif payload->>'status'='rejected' then update public.tutor_bookings set status='rejected',meet_link=null where id=b.id;
  else raise exception 'Invalid booking decision'; end if;
 else raise exception 'Unknown action'; end case;
 return coalesce(result,'true'::jsonb);
end $$;
revoke all on function public.civio_admin(text,jsonb) from public;
grant execute on function public.civio_admin(text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;

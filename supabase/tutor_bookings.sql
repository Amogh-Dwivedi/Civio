-- Run once in Supabase SQL Editor. Only authenticated, email-confirmed users can submit.
create table if not exists public.tutor_bookings (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 tutor_id text not null,
 tutor_name text not null,
 session_date date not null,
 start_time time not null,
 duration_hours smallint not null check(duration_hours between 1 and 4),
 amount_inr integer not null check(amount_inr=duration_hours*45),
 upi_reference text not null unique check(upi_reference ~ '^[A-Za-z0-9]{8,40}$'),
 status text not null default 'pending' check(status in ('pending','confirmed','rejected')),
 meet_link text,
 created_at timestamptz not null default now(),
 constraint confirmed_has_meet check(status <> 'confirmed' or meet_link ~ '^https://meet[.]google[.]com/[a-z-]+$'),
 constraint no_link_before_confirmation check(status='confirmed' or meet_link is null)
);
create index if not exists tutor_bookings_user_idx on public.tutor_bookings(user_id,created_at desc);
alter table public.tutor_bookings enable row level security;
grant usage on schema public to authenticated;
grant select,insert on public.tutor_bookings to authenticated;
-- No UPDATE or DELETE permissions for site users.
revoke update,delete on public.tutor_bookings from anon,authenticated;
drop policy if exists "tutor booking own select" on public.tutor_bookings;
create policy "tutor booking own select" on public.tutor_bookings for select to authenticated using(user_id=(select auth.uid()));
drop policy if exists "tutor booking own insert" on public.tutor_bookings;
create policy "tutor booking own insert" on public.tutor_bookings for insert to authenticated
with check (
 user_id=(select auth.uid())
 and (select auth.jwt()->>'email') is not null
 and status='pending' and meet_link is null
 and session_date >= (now() at time zone 'Asia/Kolkata')::date
 and start_time >= time '09:00' and start_time <= time '20:00'
 and (extract(hour from start_time))::integer + duration_hours <= 21
);
-- Never use a public write policy for confirmation.
-- Admin: verify receipt independently, then run (replace the values):
-- update public.tutor_bookings set status='confirmed', meet_link='https://meet.google.com/abc-defg-hij' where id='BOOKING_UUID' and status='pending';
-- To reject: update public.tutor_bookings set status='rejected' where id='BOOKING_UUID' and status='pending';
notify pgrst, 'reload schema';

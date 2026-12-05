begin;
create table if not exists public.provider_accounts(user_id uuid primary key references auth.users(id), display_name text not null, approved boolean not null default false);
alter table public.provider_accounts enable row level security;
revoke all on public.provider_accounts from anon,authenticated;
grant select on public.provider_accounts to authenticated;
create policy studio_account_read on public.provider_accounts for select to authenticated using(user_id=auth.uid());
create or replace function public.is_provider() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.provider_accounts where user_id=auth.uid() and approved) and exists(select 1 from auth.users where id=auth.uid() and email_confirmed_at is not null) $$;
revoke all on function public.is_provider() from public; grant execute on function public.is_provider() to authenticated;
create table public.provider_listings(id text primary key default gen_random_uuid()::text, owner_id uuid not null references public.provider_accounts(user_id), category text not null check(category in ('food','handicraft','tutor')), title text not null check(length(title) between 2 and 120), seller text not null, price integer not null check(price between 1 and 100000), description text not null default '', topic text not null default 'General', delivery_days integer not null default 7 check(delivery_days between 0 and 365), images text[] not null default '{}', published boolean not null default true, created_at timestamptz default now());
alter table public.provider_listings enable row level security;
revoke all on public.provider_listings from anon,authenticated;
grant select on public.provider_listings to anon,authenticated;
grant insert,update on public.provider_listings to authenticated;
create policy studio_public_read on public.provider_listings for select using(true);
create policy studio_insert on public.provider_listings for insert to authenticated with check(public.is_provider() and owner_id=auth.uid());
create policy studio_update on public.provider_listings for update to authenticated using(public.is_provider() and owner_id=auth.uid()) with check(public.is_provider() and owner_id=auth.uid());
-- Prevent changing stable IDs, ownership or impersonating another seller.
create function public.studio_listing_guard() returns trigger language plpgsql security definer set search_path='' as $$ begin if tg_op='UPDATE' then if new.id<>old.id or new.owner_id<>old.owner_id then raise exception 'Immutable listing identity'; end if; end if; select display_name into new.seller from public.provider_accounts where user_id=new.owner_id; return new; end $$;
create trigger studio_listing_guard before insert or update on public.provider_listings for each row execute function public.studio_listing_guard();
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('provider-images','provider-images',true,5242880,array['image/jpeg','image/png','image/webp']) on conflict(id) do nothing;
create policy studio_upload on storage.objects for insert to authenticated with check(bucket_id='provider-images' and public.is_provider() and (storage.foldername(name))[1]=auth.uid()::text);
create table if not exists public.service_reviews(user_id uuid not null references auth.users(id),service_id text not null,display_name text not null,rating integer not null check(rating between 1 and 5),body text not null check(length(body) between 10 and 1500),created_at timestamptz default now(),primary key(user_id,service_id));
alter table public.service_reviews enable row level security;
grant select on public.service_reviews to anon,authenticated; grant insert,update on public.service_reviews to authenticated;
create policy studio_reviews_read on public.service_reviews for select using(true);
-- use a security definer verification helper rather than exposing auth.users
create function public.studio_verified() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from auth.users where id=auth.uid() and email_confirmed_at is not null) $$;
create policy studio_reviews_insert on public.service_reviews for insert to authenticated with check(user_id=auth.uid() and public.studio_verified());
create policy studio_reviews_update on public.service_reviews for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid() and public.studio_verified());
create table public.provider_replies(service_id text not null references public.provider_listings(id), reviewer_id uuid not null, body text not null check(length(body) between 1 and 1500), primary key(service_id,reviewer_id));
alter table public.provider_replies enable row level security;
grant select on public.provider_replies to anon,authenticated; grant insert,update,delete on public.provider_replies to authenticated;
create policy studio_reply_read on public.provider_replies for select using(true);
create policy studio_reply_write on public.provider_replies for all to authenticated using(public.is_provider() and exists(select 1 from public.provider_listings l where l.id=service_id and l.owner_id=auth.uid())) with check(public.is_provider() and exists(select 1 from public.provider_listings l where l.id=service_id and l.owner_id=auth.uid()) and exists(select 1 from public.service_reviews r where r.service_id=provider_replies.service_id and r.user_id=reviewer_id));
-- Finance RPC returns only the provider's own booking totals, not customer payment references.
create function public.provider_finances() returns table(status text, bookings bigint, amount bigint) language sql stable security definer set search_path='' as $$ select b.status,count(*),sum(b.amount_inr)::bigint from public.tutor_bookings b join public.provider_listings l on l.id=b.tutor_id where l.owner_id=auth.uid() and public.is_provider() group by b.status $$;
revoke all on function public.provider_finances() from public; grant execute on function public.provider_finances() to authenticated;
-- Allow variable hourly rates for new bookings; validate against catalogue on insert.
alter table public.tutor_bookings drop constraint if exists tutor_bookings_amount_inr_check;
create function public.studio_booking_price() returns trigger language plpgsql security definer set search_path='' as $$ declare rate integer; live boolean; begin select price,published into rate,live from public.provider_listings where id=new.tutor_id and category='tutor'; if found and not live then raise exception 'Listing unavailable'; end if; if new.amount_inr<>coalesce(rate,45)*new.duration_hours then raise exception 'Price changed; reload the listing'; end if; return new; end $$;
create trigger studio_booking_price before insert on public.tutor_bookings for each row execute function public.studio_booking_price();
notify pgrst,'reload schema';
commit;

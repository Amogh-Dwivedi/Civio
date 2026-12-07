begin;
update public.delivery_rates set max_km=20 where id=1;
alter table public.delivery_quotes add column if not exists pickup_snapshot jsonb, add column if not exists dropoff_snapshot jsonb;
create table if not exists public.craft_orders(id uuid primary key default gen_random_uuid(), quote_id uuid unique not null references public.delivery_quotes(id), buyer_id uuid not null references auth.users(id), seller_id uuid not null references auth.users(id), listing_id text not null references public.provider_listings(id), title text not null, item_price integer not null, fee_inr integer not null, distance_m integer not null, pickup jsonb not null, dropoff jsonb not null, notes text not null default '', status text not null default 'requested' check(status in ('requested','accepted','preparing','out_for_delivery','delivered','cancelled')), created_at timestamptz not null default now());
alter table public.craft_orders enable row level security;
revoke all on public.craft_orders from anon,authenticated;
grant select on public.craft_orders to authenticated;
drop policy if exists craft_order_read on public.craft_orders;
create policy craft_order_read on public.craft_orders for select to authenticated using(buyer_id=auth.uid() or (seller_id=auth.uid() and public.is_provider()) or public.is_civio_admin());
create or replace function public.place_craft_order(qid uuid, instructions text default '') returns uuid language plpgsql security definer set search_path='' as $$
declare q public.delivery_quotes%rowtype; l public.provider_listings%rowtype; oid uuid;
begin
if not exists(select 1 from auth.users where id=auth.uid() and email_confirmed_at is not null) then raise exception 'Verified sign-in required'; end if;
select * into q from public.delivery_quotes where id=qid and user_id=auth.uid() for update;
if not found then raise exception 'Quote not found'; end if;
select id into oid from public.craft_orders where quote_id=qid; if found then return oid; end if;
if q.expires_at<=now() or q.pickup_snapshot is null or q.dropoff_snapshot is null then raise exception 'Calculate a fresh quote'; end if;
select * into l from public.provider_listings where id=q.listing_id and published and category='handicraft';
if not found or l.price<>q.item_price or not exists(select 1 from public.provider_accounts where user_id=l.owner_id and approved) then raise exception 'Listing changed; calculate again'; end if;
if not exists(select 1 from public.delivery_rates where id=1 and q.distance_m<=max_km*1000) then raise exception 'Outside delivery area'; end if;
insert into public.craft_orders(quote_id,buyer_id,seller_id,listing_id,title,item_price,fee_inr,distance_m,pickup,dropoff,notes) values(q.id,auth.uid(),l.owner_id,l.id,l.title,q.item_price,q.fee_inr,q.distance_m,q.pickup_snapshot,q.dropoff_snapshot,left(coalesce(instructions,''),1000)) returning id into oid; return oid;
end $$;
revoke all on function public.place_craft_order(uuid,text) from public; grant execute on function public.place_craft_order(uuid,text) to authenticated;
create or replace function public.advance_craft_order(oid uuid, next_status text) returns void language plpgsql security definer set search_path='' as $$ declare o public.craft_orders%rowtype; begin
select * into o from public.craft_orders where id=oid for update;
if not found or not (public.is_civio_admin() or (o.seller_id=auth.uid() and public.is_provider())) then raise exception 'Not authorised'; end if;
if not ((o.status='requested' and next_status in ('accepted','cancelled')) or (o.status='accepted' and next_status in ('preparing','cancelled')) or (o.status='preparing' and next_status in ('out_for_delivery','cancelled')) or (o.status='out_for_delivery' and next_status='delivered')) then raise exception 'Invalid status transition'; end if;
update public.craft_orders set status=next_status where id=oid; end $$;
revoke all on function public.advance_craft_order(uuid,text) from public; grant execute on function public.advance_craft_order(uuid,text) to authenticated;
notify pgrst,'reload schema'; commit;

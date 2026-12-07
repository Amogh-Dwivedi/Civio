begin;
alter table public.provider_listings add column if not exists product_details jsonb not null default '{}'::jsonb;
alter table public.provider_listings drop constraint if exists product_details_shape;
alter table public.provider_listings add constraint product_details_shape check(jsonb_typeof(product_details)='object' and octet_length(product_details::text)<=24000);
create or replace function public.save_provider_listing_meeting(listing_id text, listing jsonb, meeting text) returns text language plpgsql security definer set search_path='' as $$
declare lid text; seller_name text; cat text:=listing->>'category';
begin
 if not public.is_provider() then raise exception 'Provider access required'; end if;
 select display_name into seller_name from public.provider_accounts where user_id=auth.uid();
 if cat='tutor' and coalesce(meeting,'')<>'' and not public.valid_meeting_link(meeting) then raise exception 'Enter a valid Google Meet or Teams URL'; end if;
 if listing_id is null then
 insert into public.provider_listings(owner_id,seller,category,title,price,topic,delivery_days,description,images,published,product_details) values(auth.uid(),seller_name,cat,listing->>'title',(listing->>'price')::integer,listing->>'topic',(listing->>'delivery_days')::integer,listing->>'description',array(select jsonb_array_elements_text(listing->'images')),(listing->>'published')::boolean,case when cat='handicraft' then coalesce(listing->'product_details','{}'::jsonb) else '{}'::jsonb end) returning id into lid;
 else
 update public.provider_listings set category=cat,title=listing->>'title',price=(listing->>'price')::integer,topic=listing->>'topic',delivery_days=(listing->>'delivery_days')::integer,description=listing->>'description',images=array(select jsonb_array_elements_text(listing->'images')),published=(listing->>'published')::boolean,product_details=case when cat='handicraft' then coalesce(listing->'product_details','{}'::jsonb) else '{}'::jsonb end where id=listing_id and owner_id=auth.uid() returning id into lid;
 if lid is null then raise exception 'Listing not owned by you'; end if;
 end if;
 if cat='tutor' and coalesce(meeting,'')<>'' then insert into public.provider_meetings values(lid,meeting) on conflict on constraint provider_meetings_pkey do update set meeting_link=excluded.meeting_link; else delete from public.provider_meetings m where m.listing_id=lid; end if;
 return lid;
end $$;
revoke all on function public.save_provider_listing_meeting(text,jsonb,text) from public;
grant execute on function public.save_provider_listing_meeting(text,jsonb,text) to authenticated;
notify pgrst,'reload schema';
commit;

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
const cors={'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type','Access-Control-Allow-Methods':'POST, OPTIONS'};
Deno.serve(async req=>{
 const respond=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,'Content-Type':'application/json'}});
 if(req.method==='OPTIONS')return new Response(null,{headers:cors});
 if(req.method!=='POST')return respond({error:'Method not allowed'},405);
 try{
 const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
 const token=req.headers.get('Authorization')?.replace(/^Bearer /i,'');
 if(!token)return respond({error:'Sign in required'},401);
 const {data:{user},error}=await db.auth.getUser(token);
 if(error||!user?.email_confirmed_at)return respond({error:'Verified account required'},401);
 const {listing_id}=await req.json();
 if(typeof listing_id!=='string'||listing_id.length>200)return respond({error:'Invalid listing'},400);
 const get=async(q:any)=>{const r=await q;if(r.error)throw Error('Database lookup failed');return r.data;};
 const listing=await get(db.from('provider_listings').select('id,owner_id,price,category,published').eq('id',listing_id).maybeSingle());
 if(!listing?.published||listing.category!=='handicraft')return respond({error:'Delivery unavailable for this listing'},400);
 const provider=await get(db.from('provider_accounts').select('approved').eq('user_id',listing.owner_id).maybeSingle());
 if(!provider?.approved)return respond({error:'Provider unavailable'},400);
 const pickup=await get(db.from('delivery_addresses').select('address,lat,lon').eq('user_id',listing.owner_id).eq('kind','pickup').maybeSingle());
 const drop=await get(db.from('delivery_addresses').select('address,lat,lon').eq('user_id',user.id).eq('kind','dropoff').maybeSingle());
 if(!pickup||!drop)return respond({error:!pickup?'Provider has not configured pickup location':'Save your delivery address first'},400);
 const rates=await get(db.from('delivery_rates').select('*').eq('id',1).single());
 const key=Deno.env.get('ORS_API_KEY');if(!key)throw Error('Routing service not configured');
 const route=await fetch('https://api.openrouteservice.org/v2/directions/driving-car/json',{method:'POST',headers:{Authorization:key,'Content-Type':'application/json'},body:JSON.stringify({coordinates:[[pickup.lon,pickup.lat],[drop.lon,drop.lat]]}),signal:AbortSignal.timeout(15000)});
 if(!route.ok)throw Error('Road routing unavailable; try again later');
 const meters=Math.ceil((await route.json()).routes?.[0]?.summary?.distance);
 if(!Number.isFinite(meters)||meters<0)throw Error('No road route found');
 if(meters>Number(rates.max_km)*1000)return respond({error:'Outside delivery area',distance_m:meters},400);
 const fee=Math.ceil(rates.base_fee+Math.max(0,meters/1000-Number(rates.included_km))*rates.extra_per_km);
 const quote=await get(db.from('delivery_quotes').insert({user_id:user.id,listing_id,distance_m:meters,fee_inr:fee,item_price:listing.price,pickup_snapshot:pickup,dropoff_snapshot:drop}).select('id,distance_m,fee_inr,item_price,expires_at').single());
 return respond(quote);
 }catch(e){return respond({error:e instanceof Error?e.message:'Quote failed'},500);}
});

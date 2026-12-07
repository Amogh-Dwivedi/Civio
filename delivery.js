/* Shared delivery address editor. Coordinates are confirmed on a map. */
window.CivioDelivery={async address(root,db,kind){
 const {data:{user}}=await db.auth.getUser();if(!user?.email_confirmed_at)throw Error('Verified sign-in required');
 root.innerHTML='<label>Full address<textarea maxlength="500" rows="3"></textarea></label><div style="height:230px;border-radius:12px;margin:10px 0" data-map></div><button type="button" data-gps>Use my location</button> <button type="button" data-save>Save address</button><p data-status role="status"></p>';
 const status=root.querySelector('[data-status]'),text=root.querySelector('textarea');
 const r=await db.from('delivery_addresses').select('*').eq('user_id',user.id).eq('kind',kind).maybeSingle();if(r.error)throw Error(r.error.message);
 if(!window.L)throw Error('Map failed to load');
 let chosen=r.data?[r.data.lat,r.data.lon]:null;text.value=r.data?.address||'';
 const map=L.map(root.querySelector('[data-map]')).setView(chosen||[30.3165,78.0322],13);
 L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png',{attribution:'&copy; OpenStreetMap contributors',maxZoom:19}).addTo(map);
 let saved=!!r.data; text.addEventListener("input",()=>{saved=false;}); let marker;function pin(p){saved=false;chosen=[p.lat,p.lng];if(marker)marker.setLatLng(p);else{marker=L.marker(p,{draggable:true}).addTo(map);marker.on('dragend',()=>pin(marker.getLatLng()));}status.textContent='Pin selected. Save to confirm.';}
 if(chosen){pin(L.latLng(...chosen));saved=true;}map.on('click',e=>pin(e.latlng));setTimeout(()=>map.invalidateSize(),150);
 root.querySelector('[data-gps]').onclick=()=>navigator.geolocation? navigator.geolocation.getCurrentPosition(p=>{const point=L.latLng(p.coords.latitude,p.coords.longitude);pin(point);map.setView(point,17);},()=>status.textContent='Location unavailable. Tap the map instead.',{enableHighAccuracy:true,timeout:15000,maximumAge:0}):status.textContent='GPS unavailable. Tap the map instead.';
 root.querySelector('[data-save]').onclick=async()=>{if(!chosen||text.value.trim().length<5){status.textContent='Enter address and select a map pin.';return;}const result=await db.from('delivery_addresses').upsert({user_id:user.id,kind,address:text.value.trim(),lat:chosen[0],lon:chosen[1]});saved=!result.error;status.textContent=result.error?result.error.message:'Address saved.';};
 return {isSaved:()=>saved};
}};

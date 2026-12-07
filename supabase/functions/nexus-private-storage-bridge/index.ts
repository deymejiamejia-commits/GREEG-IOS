import { createClient } from "npm:@supabase/supabase-js@2.50.0";
const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
const adminKey = secretKeys ? JSON.parse(secretKeys)["default"] : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(Deno.env.get("SUPABASE_URL")!, adminKey, { auth: { persistSession: false, autoRefreshToken: false } });
const PUBLIC_KEYS: Record<string,string> = {
 "3105":"MEXfDeTix7t3p4+A2SpJltaT93xO4t9JIJvw3srvfHc=",
 "3106":"KS2yrMh/UUVOf79YLpRrWRzPnAJQf9mJqmTs6Eu8jgg="
};
function b64(s:string):Uint8Array { const r=atob(s); return Uint8Array.from(r,c=>c.charCodeAt(0)); }
function canonical(v:unknown):string {
 if(Array.isArray(v)) return "["+v.map(canonical).join(",")+"]";
 if(v && typeof v==="object"){const o=v as Record<string,unknown>;return "{"+Object.keys(o).sort().map(k=>JSON.stringify(k)+":"+canonical(o[k])).join(",")+"}";}
 return JSON.stringify(v);
}
function json(v:unknown,status=200){return new Response(JSON.stringify(v),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});}
async function digest(bytes:Uint8Array):Promise<string>{const d=await crypto.subtle.digest("SHA-256",bytes);return Array.from(new Uint8Array(d)).map(x=>x.toString(16).padStart(2,"0")).join("");}
async function verifyP256(publicKeyB64:string, signatureB64:string, message:string):Promise<boolean>{
 const pub=b64(publicKeyB64), sig=b64(signatureB64);
 if(pub.length!==65||pub[0]!==4||sig.length!==64)return false;
 const key=await crypto.subtle.importKey("raw",pub,{name:"ECDSA",namedCurve:"P-256"},false,["verify"]);
 return await crypto.subtle.verify({name:"ECDSA",hash:"SHA-256"},key,sig,new TextEncoder().encode(message));
}
async function activeDevice(app_id:string,device_hash:string):Promise<boolean>{
 const {data:devices,error:de}=await admin.from("nexus_devices").select("license_id").eq("app_id",app_id).eq("device_hash",device_hash).is("deactivated_at",null).limit(1);
 if(de||!devices||devices.length===0)return false;
 const {data:lic,error:le}=await admin.from("nexus_licenses").select("id,status,expires_at").eq("id",devices[0].license_id).maybeSingle();
 return !le && !!lic && lic.status==="active" && new Date(lic.expires_at).getTime()>Date.now();
}
async function consumeChallenge(id:string):Promise<boolean>{
 const {data,error}=await admin.from("nexus_attestation_challenges").update({consumed_at:new Date().toISOString()}).eq("id",id).is("consumed_at",null).select("id");
 return !error && !!data && data.length===1;
}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS") return new Response(null,{status:204});
 if(req.method!=="POST") return json({error:"method_not_allowed"},405);
 try{
  const raw=await req.text(); if(raw.length>3_000_000)return json({error:"payload_too_large"},413);
  const p=JSON.parse(raw); const {op,app_id,slot,sent_at,nonce}=p??{};
  if(!["3105","3106"].includes(app_id)||typeof op!=="string"||typeof slot!=="string"||!/^[A-Za-z0-9_]{1,50}$/.test(slot)||!Number.isSafeInteger(sent_at)||Math.abs(Date.now()-sent_at)>60_000||typeof nonce!=="string"||!/^[a-f0-9]{32}$/.test(nonce))return json({error:"invalid_request"},400);
  const key=await crypto.subtle.importKey("raw",b64(PUBLIC_KEYS[app_id]),{name:"Ed25519"},false,["verify"]);
  const ok=await crypto.subtle.verify({name:"Ed25519"},key,b64(req.headers.get("X-VM-Signature")??""),new TextEncoder().encode(canonical(p)));
  if(!ok)return json({error:"unauthorized"},401);
  const {error:nonceErr}=await admin.from("nexus_bridge_nonces").insert({nonce,app_id,expires_at:new Date(Date.now()+120000).toISOString()});
  if(nonceErr)return json({error:"request_replayed"},409);
  await admin.from("nexus_bridge_nonces").delete().lt("expires_at",new Date().toISOString());

  if(op==="attest_challenge"){
   if(slot!=="security"||!["enroll","request"].includes(p.purpose)||typeof p.request_scope!=="string"||p.request_scope.length>120||typeof p.license_hash!=="string"||!/^[a-f0-9]{64}$/.test(p.license_hash)||typeof p.device_hash!=="string"||!/^[a-f0-9]{64}$/.test(p.device_hash))return json({error:"invalid_challenge_request"},400);
   if((p.purpose==="enroll"&&(p.request_scope!=="register"||p.key_id!==null))||(p.purpose==="request"&&(!p.key_id||p.request_scope!="/api/v1/catalog"&&!p.request_scope.startsWith("/api/v1/patches/")&&!p.request_scope.startsWith("/api/v1/ui-assets/"))))return json({error:"invalid_challenge_scope"},400);
   if(!await activeDevice(app_id,p.device_hash))return json({error:"license_denied"},403);
   if(p.purpose==="request"){
    const {data:registered,error:ke}=await admin.from("nexus_client_attestation_keys").select("id").eq("app_id",app_id).eq("license_hash",p.license_hash).eq("device_hash",p.device_hash).eq("key_id",p.key_id).is("revoked_at",null).gt("expires_at",new Date().toISOString()).maybeSingle();
    if(ke||!registered)return json({error:"client_key_not_registered"},403);
   }
   const challengeId=crypto.randomUUID();
   const random=new Uint8Array(32);crypto.getRandomValues(random);
   const challenge=Array.from(random).map(x=>x.toString(16).padStart(2,"0")).join("");
   const {error:ie}=await admin.from("nexus_attestation_challenges").insert({
    id:challengeId,app_id,device_hash:p.device_hash,license_hash:p.license_hash,
    purpose:p.purpose,request_scope:p.request_scope,key_id:p.key_id,
    challenge_hash:await digest(new TextEncoder().encode(challenge)),
    expires_at:new Date(Date.now()+60_000).toISOString()
   });
   if(ie)return json({error:"challenge_creation_failed"},503);
   return json({challenge_id:challengeId,challenge});
  }

  if(op==="attest_register"){
   if(slot!=="security"||typeof p.license_hash!=="string"||!/^[a-f0-9]{64}$/.test(p.license_hash)||typeof p.device_hash!=="string"||!/^[a-f0-9]{64}$/.test(p.device_hash)||typeof p.key_id!=="string"||p.key_id.length>80||typeof p.challenge_id!=="string"||typeof p.challenge!=="string"||typeof p.public_key_b64!=="string"||typeof p.encryption_public_key_b64!=="string"||typeof p.client_signature!=="string")return json({error:"invalid_registration"},400);
   const encryptionPublic=b64(p.encryption_public_key_b64);if(encryptionPublic.length!==65||encryptionPublic[0]!==4)return json({error:"invalid_encryption_public_key"},400);
   const {data:ch,error:ce}=await admin.from("nexus_attestation_challenges").select("id,challenge_hash,expires_at,consumed_at").eq("id",p.challenge_id).eq("app_id",app_id).eq("license_hash",p.license_hash).eq("device_hash",p.device_hash).eq("purpose","enroll").eq("request_scope","register").is("consumed_at",null).gt("expires_at",new Date().toISOString()).maybeSingle();
   if(ce||!ch||ch.challenge_hash!==await digest(new TextEncoder().encode(p.challenge)))return json({error:"challenge_invalid"},403);
   if(!await activeDevice(app_id,p.device_hash))return json({error:"license_denied"},403);
   const message=["VMSTORE-CLIENT-KEY-ENROLL-V1",app_id,p.license_hash,p.device_hash,p.challenge_id,p.challenge,p.key_id,p.public_key_b64,p.encryption_public_key_b64].join("\n");
   if(!await verifyP256(p.public_key_b64,p.client_signature,message))return json({error:"client_signature_invalid"},403);
   if(!await consumeChallenge(p.challenge_id))return json({error:"challenge_replayed"},409);
   const {error:ke}=await admin.from("nexus_client_attestation_keys").insert({app_id,license_hash:p.license_hash,device_hash:p.device_hash,key_id:p.key_id,public_key_b64:p.public_key_b64,encryption_public_key_b64:p.encryption_public_key_b64});
   if(ke)return json({error:"client_key_registration_failed"},409);
   return json({registered:true});
  }

  if(op==="attest_verify"){
   if(slot!=="security"||typeof p.license_hash!=="string"||!/^[a-f0-9]{64}$/.test(p.license_hash)||typeof p.device_hash!=="string"||!/^[a-f0-9]{64}$/.test(p.device_hash)||typeof p.key_id!=="string"||typeof p.challenge_id!=="string"||typeof p.challenge!=="string"||typeof p.request_scope!=="string"||p.method!=="POST"||p.path!==p.request_scope||typeof p.body_sha256!=="string"||!/^[a-f0-9]{64}$/.test(p.body_sha256)||!Number.isSafeInteger(p.sent_at_ms)||Math.abs(Date.now()-p.sent_at_ms)>60_000||typeof p.client_signature!=="string")return json({attested:false},400);
   const {data:ch,error:ce}=await admin.from("nexus_attestation_challenges").select("id,challenge_hash,expires_at").eq("id",p.challenge_id).eq("app_id",app_id).eq("license_hash",p.license_hash).eq("device_hash",p.device_hash).eq("purpose","request").eq("request_scope",p.request_scope).eq("key_id",p.key_id).is("consumed_at",null).gt("expires_at",new Date().toISOString()).maybeSingle();
   if(ce||!ch||ch.challenge_hash!==await digest(new TextEncoder().encode(p.challenge)))return json({attested:false},403);
   if(!await activeDevice(app_id,p.device_hash))return json({attested:false},403);
   const {data:clientKey,error:ke}=await admin.from("nexus_client_attestation_keys").select("id,public_key_b64,encryption_public_key_b64").eq("app_id",app_id).eq("license_hash",p.license_hash).eq("device_hash",p.device_hash).eq("key_id",p.key_id).is("revoked_at",null).gt("expires_at",new Date().toISOString()).maybeSingle();
   if(ke||!clientKey)return json({attested:false},403);
   const message=["VMSTORE-CLIENT-REQUEST-V1",app_id,p.license_hash,p.device_hash,p.challenge_id,p.challenge,p.request_scope,p.method,p.path,p.body_sha256,String(p.sent_at_ms)].join("\n");
   if(!await verifyP256(clientKey.public_key_b64,p.client_signature,message))return json({attested:false},403);
   if(!await consumeChallenge(p.challenge_id))return json({attested:false},409);
   await admin.from("nexus_client_attestation_keys").update({last_used_at:new Date().toISOString()}).eq("id",clientKey.id);
   if(typeof clientKey.encryption_public_key_b64!=="string"||clientKey.encryption_public_key_b64.length===0)return json({attested:false},403);
    return json({attested:true,encryption_public_key_b64:clientKey.encryption_public_key_b64});
  }

  if(op==="license_sync"){
   if(slot!=="security"||typeof p.license_hash!=="string"||!/^[a-f0-9]{64}$/.test(p.license_hash)||typeof p.device_hash!=="string"||!/^[a-f0-9]{64}$/.test(p.device_hash)||typeof p.expires_at!=="string")return json({ok:false,error:"invalid_license_mirror"},400);
   const expiryMs=Date.parse(p.expires_at);
   if(!Number.isFinite(expiryMs)||expiryMs<=Date.now())return json({ok:false,error:"invalid_license_expiry"},400);
   const {data:lic,error:le}=await admin.from("nexus_licenses").upsert({
    app_id,license_hash:p.license_hash,status:"active",
    expires_at:new Date(expiryMs).toISOString(),max_devices:1
   },{onConflict:"app_id,license_hash"}).select("id").single();
   if(le||!lic)return json({ok:false,error:"license_mirror_unavailable"},503);
   const {data:device,error:de}=await admin.from("nexus_devices").select("id")
    .eq("license_id",lic.id).eq("app_id",app_id).eq("device_hash",p.device_hash)
    .is("deactivated_at",null).maybeSingle();
   if(de)return json({ok:false,error:"device_mirror_unavailable"},503);
   if(device){
    const {error:ue}=await admin.from("nexus_devices").update({last_seen_at:new Date().toISOString()}).eq("id",device.id);
    if(ue)return json({ok:false,error:"device_mirror_update_failed"},503);
   }else{
    const {count,error:ce}=await admin.from("nexus_devices").select("id",{count:"exact",head:true})
     .eq("license_id",lic.id).is("deactivated_at",null);
    if(ce||((count??0)>=1))return json({ok:false,error:"device_limit_reached"},403);
    const {error:ie}=await admin.from("nexus_devices").insert({license_id:lic.id,app_id,device_hash:p.device_hash});
    if(ie)return json({ok:false,error:"device_mirror_insert_failed"},409);
   }
   return json({ok:true});
  }

  if(op==="license"){
   if(slot!=="security"||typeof p.license_hash!=="string"||!/^[a-f0-9]{64}$/.test(p.license_hash)||typeof p.device_hash!=="string"||!/^[a-f0-9]{64}$/.test(p.device_hash))return json({valid:false},400);
   const {data:lic,error:le}=await admin.from("nexus_licenses").select("id,status,expires_at,max_devices").eq("app_id",app_id).eq("license_hash",p.license_hash).maybeSingle();
   if(le||!lic||lic.status!=="active"||(lic.expires_at&&new Date(lic.expires_at).getTime()<=Date.now()))return json({valid:false});
   const {data:device,error:de}=await admin.from("nexus_devices").select("id").eq("license_id",lic.id).eq("app_id",app_id).eq("device_hash",p.device_hash).is("deactivated_at",null).maybeSingle();
   if(de)return json({valid:false},503);
   if(device){
    await admin.from("nexus_devices").update({last_seen_at:new Date().toISOString()}).eq("id",device.id);
   }else{
    const {count,error:ce}=await admin.from("nexus_devices").select("id",{count:"exact",head:true}).eq("license_id",lic.id).is("deactivated_at",null);
    if(ce||((count??0)>=lic.max_devices))return json({valid:false,state:"device_mismatch"});
    const {error:ie}=await admin.from("nexus_devices").insert({license_id:lic.id,app_id,device_hash:p.device_hash});
    if(ie)return json({valid:false,state:"device_mismatch"});
   }
   return json({valid:true,expires_at:lic.expires_at,allowed_slots:["head","neck","chest","drag","bubbles","nexus_logo","holo_personaje","sky_mia","sky_scarface","sky_nexus","texture_goku","texture_gordo","texture_javier_miller","texture_maduro_nike","texture_maduro_preso_2","texture_presidente_el_salvador","texture_zelika_gordo","texture_zelika_normal"]});
  }

  if(op!=="download")return json({error:"unsupported_operation"},400);
  if(slot==="catalog_metadata_v2"){
   const {data:rows,error}=await admin.from("nexus_patch_catalog").select("id,slot,display_name,storage_bucket,storage_path,sha256").eq("app_id",app_id).eq("enabled",true);
   const expectedSlots=new Set(["HEAD","NECK","CHEST","DRAG","BUBBLES","NEXUS_LOGO","HOLO_PERSONAJE","SKY_MIA","SKY_SCARFACE","SKY_NEXUS","TEXTURE_GOKU","TEXTURE_GORDO","TEXTURE_JAVIER_MILLER","TEXTURE_MADURO_NIKE","TEXTURE_MADURO_PRESO_2","TEXTURE_PRESIDENTE_EL_SALVADOR","TEXTURE_ZELIKA_GORDO","TEXTURE_ZELIKA_NORMAL"]);
   if(error||!rows||rows.length!==18||new Set(rows.map((r:any)=>String(r.slot).toUpperCase())).size!==18||rows.some((r:any)=>!expectedSlots.has(String(r.slot).toUpperCase()))||[...expectedSlots].some(s=>!rows.some((r:any)=>String(r.slot).toUpperCase()===s)))return json({error:"catalog_unavailable"},503);
   const slots:Record<string,unknown>={};
   for(const row of rows){
    const {data:file,error:de}=await admin.storage.from(row.storage_bucket).download(row.storage_path);
    if(de||!file)return json({error:"package_unavailable"},503);
    const bytes=new Uint8Array(await file.arrayBuffer());if(!bytes.length||bytes.length>32*1024*1024)return json({error:"invalid_package_size"},503);
    const actualHash=await digest(bytes);
    if(row.sha256 && !/^0{64}$/.test(row.sha256) && row.sha256!==actualHash)return json({error:"package_integrity_failed"},503);
    if(row.sha256!==actualHash){const {error:he}=await admin.from("nexus_patch_catalog").update({sha256:actualHash}).eq("id",row.id);if(he)return json({error:"catalog_hash_update_failed"},503);}
    const slotName=String(row.slot).toUpperCase();
    const imagePaths:Record<string,string>={
     "NEXUS_LOGO":"Holograma logo.png",
     "BUBBLES":"Holograma borbujas.jpeg",
     "SKY_NEXUS":"FOTOS CIELOS MOD 3105/Logo nexus.jpeg",
     "SKY_MIA":"FOTOS CIELOS MOD 3105/Mujer.jpeg",
     "SKY_SCARFACE":"FOTOS CIELOS MOD 3105/SCARFACE.jpeg",
     "TEXTURE_GOKU":"Goku.jpeg",
     "TEXTURE_GORDO":"Gordoo.jpeg",
     "TEXTURE_JAVIER_MILLER":"Javier.jpeg",
     "TEXTURE_MADURO_NIKE":"Maduro nike.jpeg",
     "TEXTURE_MADURO_PRESO_2":"Maduro preso.jpeg",
     "TEXTURE_PRESIDENTE_EL_SALVADOR":"Presidente del salvador.png.JPG",
     "TEXTURE_ZELIKA_GORDO":"Zelika Gordo.jpeg",
     "TEXTURE_ZELIKA_NORMAL":"Zelika normal.png.JPG"
    };
    let imageURL:string|undefined;
    const imagePath=imagePaths[slotName];
    if(imagePath){
     const imageBucket=slotName.startsWith("TEXTURE_")||slotName==="BUBBLES"||slotName==="NEXUS_LOGO"?"nexus-3105-textures":"nexus-3105-patches";
     const {data:signed,error:se}=await admin.storage.from(imageBucket).createSignedUrl(imagePath,3600);
     if(se||!signed?.signedUrl)return json({error:"preview_unavailable",slot:slotName},503);
     imageURL=signed.signedUrl;
    }
    slots[slotName.toLowerCase()]={packageID:row.id,sha256:actualHash,displayName:row.display_name,...(imageURL?{imageURL}:{})};
   }
   const {data:bg,error:bgErr}=await admin.storage.from("nexus-3105-patches").createSignedUrl("FOTOS CIELOS MOD 3105/Logo nexus.jpeg",3600);
   if(bgErr||!bg?.signedUrl)return json({error:"background_preview_unavailable"},503);
   const catalogPayload=JSON.stringify({app_id,version:2,slots,backgroundImageURL:bg.signedUrl});
   const catalogHash=await digest(new TextEncoder().encode(catalogPayload));
   return new Response(catalogPayload,{status:200,headers:{"Content-Type":"application/json","Cache-Control":"no-store","X-VM-SHA256":catalogHash,"X-Content-Type-Options":"nosniff"}});
  }
  if(slot==="ui_save_button"){
   if(app_id!=="3106")return json({error:"package_not_found"},404);
   const {data:file,error:de}=await admin.storage.from("nexus-3106-patches").download("Path de cielos mod/IMG_0962.jpeg");
   if(de||!file)return json({error:"asset_unavailable"},404);
   const bytes=new Uint8Array(await file.arrayBuffer());
   if(!bytes.length||bytes.length>2*1024*1024)return json({error:"invalid_asset_size"},503);
   const actualHash=await digest(bytes);
   return new Response(bytes,{status:200,headers:{"Content-Type":"image/jpeg","Content-Length":String(bytes.length),"X-VM-SHA256":actualHash,"Cache-Control":"no-store, private","X-Content-Type-Options":"nosniff"}});
  }
  const {data:row,error}=await admin.from("nexus_patch_catalog").select("storage_bucket,storage_path,sha256").eq("app_id",app_id).eq("slot",slot.toUpperCase()).eq("enabled",true).maybeSingle();
  if(error||!row)return json({error:"package_not_found"},404);
  const {data:file,error:de}=await admin.storage.from(row.storage_bucket).download(row.storage_path);
  if(de||!file)return json({error:"package_unavailable"},503);
  const bytes=new Uint8Array(await file.arrayBuffer());if(!bytes.length||bytes.length>32*1024*1024)return json({error:"invalid_package_size"},503);
  const actualHash=await digest(bytes);
  if(row.sha256 && !/^0{64}$/.test(row.sha256) && row.sha256!==actualHash)return json({error:"package_integrity_failed"},503);
  if(row.sha256!==actualHash){const {error:he}=await admin.from("nexus_patch_catalog").update({sha256:actualHash}).eq("app_id",app_id).eq("slot",slot.toUpperCase());if(he)return json({error:"catalog_hash_update_failed"},503);}
  return new Response(bytes,{status:200,headers:{"Content-Type":"application/octet-stream","Content-Length":String(bytes.length),"X-VM-SHA256":actualHash,"Cache-Control":"no-store, private","X-Content-Type-Options":"nosniff"}});
 }catch(_e){return json({error:"internal_error"},500);}
});
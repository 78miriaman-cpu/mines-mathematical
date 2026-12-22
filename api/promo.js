const SUPABASE_URL = process.env.SUPABASE_URL;
const SERVICE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;
export default async function handler(req,res){
 if(req.method!=="POST"){res.setHeader("Allow","POST");return res.status(405).json({error:"Method not allowed"});}
 if(!SUPABASE_URL||!SERVICE_KEY)return res.status(500).json({error:"Server configuration is incomplete"});
 const auth=req.headers.authorization||"",token=auth.startsWith("Bearer ")?auth.slice(7):"";
 if(!token)return res.status(401).json({error:"Sign in required"});
 const code=String(req.body?.code||"").trim().toUpperCase();
 if(!code)return res.status(400).json({error:"Enter a promo code"});
 try{
  const verify=await fetch(`${SUPABASE_URL}/auth/v1/user`,{headers:{apikey:SERVICE_KEY,Authorization:`Bearer ${token}`}});
  if(!verify.ok)return res.status(401).json({error:"Session invalid. Sign in again."});
  const response=await fetch(`${SUPABASE_URL}/rest/v1/rpc/redeem_demo_promo`,{method:"POST",headers:{apikey:SERVICE_KEY,Authorization:`Bearer ${token}`,"Content-Type":"application/json"},body:JSON.stringify({p_code:code})});
  const data=await response.json().catch(()=>({}));
  if(!response.ok)return res.status(400).json({error:data.message||data.details||"Promo redemption failed"});
  return res.status(200).json({success:true,data});
 }catch(e){console.error("Promo API error:",e);return res.status(500).json({error:"Promo service unavailable"});}
}
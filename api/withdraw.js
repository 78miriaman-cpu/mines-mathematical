export default async function handler(req, res) {
  if (req.method !== "POST") return res.status(405).json({ error: "Method not allowed" });
  const base = process.env.SUPABASE_URL;
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const bot = process.env.TELEGRAM_BOT_TOKEN;
  const chat = process.env.TELEGRAM_CHAT_ID;
  if (!base || !key || !bot || !chat) return res.status(500).json({ error: "Server configuration incomplete" });
  const auth = req.headers.authorization || "";
  if (!auth.startsWith("Bearer ")) return res.status(401).json({ error: "Sign in required" });
  const { crypto, address, amount } = req.body || {};
  const value = Number(amount);
  if (typeof crypto !== "string" || !crypto.trim() || typeof address !== "string" || !address.trim() || !Number.isFinite(value) || value <= 0)
    return res.status(400).json({ error: "Invalid withdrawal details" });
  try {
    const rpc = await fetch(base + "/rest/v1/rpc/request_wallet_withdrawal", {
      method: "POST", headers: { apikey: key, Authorization: auth, "Content-Type": "application/json" },
      body: JSON.stringify({ p_amount: value, p_details: crypto.trim() + " | " + address.trim() })
    });
    const data = await rpc.json();
    if (!rpc.ok) return res.status(400).json({ error: data.message || "Withdrawal failed" });
    let notified = false;
    try {
      const telegram = await fetch("https://api.telegram.org/bot" + bot + "/sendMessage", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ chat_id: chat, text: "Withdrawal request (simulated funds)\nRequest: " + data.request_id +
          "\nNetwork: " + crypto.trim() + "\nAddress: " + address.trim() + "\nAmount: " + value + " USD\nStatus: pending" })
      });
      const result = await telegram.json();
      notified = telegram.ok && result.ok;
    } catch (e) { console.error("Withdrawal notification failed"); }
    return res.status(200).json({ success: true, ...data, notified });
  } catch (e) {
    return res.status(500).json({ error: "Withdrawal request failed. Check your wallet before retrying." });
  }
}

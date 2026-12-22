export default async function handler(req, res) {
  if (req.method !== "POST") return res.status(405).json({ error: "Method not allowed" });
  try {
    const base = process.env.SUPABASE_URL;
    const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
    const bot = process.env.TELEGRAM_BOT_TOKEN;
    const chatId = process.env.TELEGRAM_CHAT_ID;
    const auth = req.headers.authorization || "";
    const accessToken = auth.startsWith("Bearer ") ? auth.slice(7) : "";
    const missing = [
      !base && "SUPABASE_URL",
      !key && "SUPABASE_SERVICE_ROLE_KEY",
      !bot && "TELEGRAM_BOT_TOKEN",
      !chatId && "TELEGRAM_CHAT_ID"
    ].filter(Boolean);
    if (missing.length) return res.status(500).json({ error: "Server configuration is incomplete", missing });
    if (!accessToken) return res.status(401).json({ error: "Please sign in before submitting a deposit request." });
    const userResponse = await fetch(base + "/auth/v1/user", { headers: { apikey: key, Authorization: "Bearer " + accessToken } });
    const user = await userResponse.json();
    if (!userResponse.ok || !user.id) return res.status(401).json({ error: "Your session expired. Please sign in again." });
    const { amount, network, txid } = req.body || {};
    const value = Number(amount);
    if (!Number.isFinite(value) || value <= 0 || value > 1000000 || typeof network !== "string" || !network.trim()) return res.status(400).json({ error: "Enter a valid demo deposit amount and network." });
    const requestId = crypto.randomUUID();
    const method = network.trim() + " | SAMPLE TXID: " + String(txid || "NOT PROVIDED").slice(0, 180);
    const insertResponse = await fetch(base + "/rest/v1/deposit_requests", {
      method: "POST",
      headers: { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json", Prefer: "return=representation" },
      body: JSON.stringify({ id: requestId, user_id: user.id, amount: value, reference: "DEMO-" + requestId, method, status: "pending" })
    });
    const inserted = await insertResponse.json();
    if (!insertResponse.ok) throw new Error(inserted.message || inserted.error || "Could not save deposit request.");
    const message = "🧾 DEMO DEPOSIT REQUEST\n\nRequest: DEMO-" + requestId +
      "\nUser: " + (user.email || user.id) + "\nAmount: " + value.toFixed(2) + " USD$" +
      "\nNetwork: " + network.trim() + "\nSample TXID: " + String(txid || "NOT PROVIDED").slice(0, 180) +
      "\n\nDEMO ONLY — NO PAYMENT RECEIVED OR VERIFIED. Approving adds demo credits only.";
    const telegramResponse = await fetch("https://api.telegram.org/bot" + bot + "/sendMessage", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ chat_id: chatId, text: message, reply_markup: { inline_keyboard: [[
        { text: "✅ APPROVE DEMO", callback_data: "dep:approve:" + requestId },
        { text: "❌ DECLINE", callback_data: "dep:decline:" + requestId }
      ]] } })
    });
    const telegram = await telegramResponse.json();
    if (!telegramResponse.ok || !telegram.ok) {
      console.error("Telegram notification failed", telegram);
      return res.status(502).json({ error: "Request saved as pending, but Telegram notification failed. Contact admin." });
    }
    return res.status(200).json({ success: true, requestId, status: "pending" });
  } catch (error) {
    console.error("Deposit request error", error);
    return res.status(500).json({ error: error.message || "Server error" });
  }
}

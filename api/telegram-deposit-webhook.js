export default async function handler(req, res) {
  if (req.method !== "POST") return res.status(405).send("Method not allowed");
  const expected = process.env.TELEGRAM_WEBHOOK_SECRET;
  if (!expected || req.headers["x-telegram-bot-api-secret-token"] !== expected) return res.status(401).send("Unauthorized");
  try {
    const query = req.body?.callback_query;
    if (!query?.data) return res.status(200).json({ ok: true });
    const bot = process.env.TELEGRAM_BOT_TOKEN;
    // Acknowledge immediately so Telegram does not leave the button spinning while Supabase processes the review.
    if (bot && query.id) {
      await fetch("https://api.telegram.org/bot" + bot + "/answerCallbackQuery", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ callback_query_id: query.id, text: "Review received. Processing..." })
      });
    }
    const match = /^dep:(approve|decline):([0-9a-f-]{36})$/i.exec(query.data);
    const base = process.env.SUPABASE_URL;
    const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
    const adminId = process.env.TELEGRAM_ADMIN_PROFILE_ID;
    const telegramAdminUserId = process.env.TELEGRAM_ADMIN_USER_ID;
    const telegramChatId = process.env.TELEGRAM_CHAT_ID;
    if (!bot || !base || !key || !adminId || !telegramAdminUserId || !telegramChatId) throw new Error("Missing Telegram review environment variables");
    if (!match) return res.status(200).json({ ok: true });
    if (String(query.from?.id) !== String(telegramAdminUserId) || String(query.message?.chat?.id) !== String(telegramChatId)) {
      await fetch("https://api.telegram.org/bot" + bot + "/answerCallbackQuery", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ callback_query_id: query.id, text: "Only the configured admin can review deposits.", show_alert: true })
      });
      return res.status(200).json({ ok: true });
    }
    const approve = match[1].toLowerCase() === "approve";
    const requestId = match[2];
    const rpc = await fetch(base + "/rest/v1/rpc/admin_review_demo_deposit_from_telegram", {
      method: "POST",
      headers: { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json" },
      body: JSON.stringify({ p_request_id: requestId, p_approve: approve, p_admin_id: adminId })
    });
    const result = await rpc.json();
    if (!rpc.ok) {
      await fetch("https://api.telegram.org/bot" + bot + "/answerCallbackQuery", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ callback_query_id: query.id, text: result.message || "Review failed.", show_alert: true })
      });
      return res.status(200).json({ ok: true });
    }
    const status = approve ? "APPROVED" : "DECLINED";
    const responseText = "DEMO DEPOSIT " + status + "\nRequest: " + requestId +
      "\nAmount: " + Number(result.amount || 0).toFixed(2) + " USD$" +
      (approve ? "\nWallet balance: " + Number(result.balance || 0).toFixed(2) + " USD$" : "\nWallet unchanged. No credit was added.") +
      "\nDemo credits only; no real payment was verified.";
    await fetch("https://api.telegram.org/bot" + bot + "/editMessageText", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ chat_id: query.message.chat.id, message_id: query.message.message_id, text: responseText })
    });
    await fetch("https://api.telegram.org/bot" + bot + "/answerCallbackQuery", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ callback_query_id: query.id, text: "Request " + status.toLowerCase() })
    });
    return res.status(200).json({ ok: true });
  } catch (error) {
    console.error("Telegram deposit webhook error", error);
    return res.status(500).json({ error: "Webhook processing failed" });
  }
}

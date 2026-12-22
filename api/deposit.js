export default async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).json({ error: "Method not allowed" });
  }

  try {
    const { amount, network, txid } = req.body || {};
    const numericAmount = Number(amount);

    if (
      !Number.isFinite(numericAmount) ||
      numericAmount <= 0 ||
      typeof network !== "string" ||
      !network.trim() ||
      typeof txid !== "string" ||
      !txid.trim()
    ) {
      return res.status(400).json({ error: "Invalid demo deposit request" });
    }

    const token = process.env.TELEGRAM_BOT_TOKEN;
    const chatId = process.env.TELEGRAM_CHAT_ID;

    if (!token || !chatId) {
      return res.status(500).json({ error: "Telegram is not configured" });
    }

    const requestId = "DEMO-" + Date.now().toString(36).toUpperCase();
    const message =
      "🧾 DEMO DEPOSIT REQUEST — PENDING\n\n" +
      `Request: ${requestId}\n` +
      `Amount: ${numericAmount} USD$\n` +
      `Network: ${network.trim()}\n` +
      `Sample TXID: ${txid.trim()}\n\n` +
      "⚠️ SIMULATION ONLY — NO PAYMENT RECEIVED OR VERIFIED.\n" +
      "Use the website's demo approval button to preview balance crediting.";

    const response = await fetch(
      `https://api.telegram.org/bot${token}/sendMessage`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ chat_id: chatId, text: message })
      }
    );

    const result = await response.json();

    if (!response.ok || !result.ok) {
      console.error("Telegram demo deposit notification failed:", result);
      return res.status(502).json({
        error: result?.description || "Telegram notification failed"
      });
    }

    return res.status(200).json({ success: true, requestId });
  } catch (error) {
    console.error("Demo deposit error:", error);
    return res.status(500).json({ error: "Server error" });
  }
}

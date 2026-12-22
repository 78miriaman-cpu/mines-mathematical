export default async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).json({ error: "Method not allowed" });
  }

  try {
    const { crypto, address, amount } = req.body || {};
    const numericAmount = Number(amount);

    if (
      typeof crypto !== "string" ||
      !crypto.trim() ||
      typeof address !== "string" ||
      !address.trim() ||
      amount === undefined ||
      amount === null ||
      amount === "" ||
      !Number.isFinite(numericAmount) ||
      numericAmount <= 0
    ) {
      return res.status(400).json({ error: "Invalid demo withdrawal" });
    }

    const token = process.env.TELEGRAM_BOT_TOKEN;
    const chatId = process.env.TELEGRAM_CHAT_ID;

    if (!token || !chatId) {
      return res.status(500).json({ error: "Telegram is not configured" });
    }

    const message =
      "🛫 DEMO WITHDRAWAL\n\n" +
      `Network: ${crypto.trim()}\n` +
      `Address: ${address.trim()}\n` +
      `Amount: ${numericAmount}\n\n` +
      "⚠️ DEMO ONLY — NO REAL FUNDS";

    const response = await fetch(
      `https://api.telegram.org/bot${token}/sendMessage`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          chat_id: chatId,
          text: message
        })
      }
    );

    const result = await response.json();

    if (!response.ok || !result.ok) {
      console.error("Telegram notification failed:", result);
      return res.status(502).json({
        error: result?.description || "Telegram notification failed"
      });
    }

    return res.status(200).json({ success: true });
  } catch (error) {
    console.error("Demo withdrawal error:", error);
    return res.status(500).json({ error: "Server error" });
  }
}

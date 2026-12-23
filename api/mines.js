const SUPABASE_URL = process.env.SUPABASE_URL;
const SERVICE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;

export default async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).json({ error: "Method not allowed" });
  }
  if (!SUPABASE_URL || !SERVICE_KEY) {
    return res.status(500).json({ error: "Server configuration is incomplete" });
  }
  const authorization = req.headers.authorization || "";
  const accessToken = authorization.startsWith("Bearer ") ? authorization.slice(7) : "";
  if (!accessToken) return res.status(401).json({ error: "Sign in required" });

  try {
    const verify = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
      headers: { apikey: SERVICE_KEY, Authorization: `Bearer ${accessToken}` }
    });
    if (!verify.ok) return res.status(401).json({ error: "Your session is invalid. Sign in again." });
    const { action, bet, mines, roundId, position } = req.body || {};
    const calls = {
      resume: ["mines_resume_round", {}],
      start: ["mines_start_round", { p_bet: Number(bet), p_mine_count: Number(mines) }],
      reveal: ["mines_reveal_tile", { p_round_id: roundId, p_position: Number(position) }],
      cashout: ["mines_cashout", { p_round_id: roundId }]
    };
    const call = calls[action];
    if (!call) return res.status(400).json({ error: "Unknown game action" });
    if (action === "start" && (!Number.isFinite(Number(bet)) || ![5,7,10,15,20,24].includes(Number(mines)))) {
      return res.status(400).json({ error: "Invalid game settings" });
    }
    if (action === "reveal" && (!roundId || !Number.isInteger(Number(position)))) {
      return res.status(400).json({ error: "Invalid tile request" });
    }
    if (action === "cashout" && !roundId) return res.status(400).json({ error: "Missing round" });

    const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${call[0]}`, {
      method: "POST",
      headers: {
        apikey: SERVICE_KEY,
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json"
      },
      body: JSON.stringify(call[1])
    });
    const data = await response.json().catch(() => ({}));
    if (!response.ok) return res.status(400).json({ error: data.message || data.details || "Game action failed" });
    return res.status(200).json({ success: true, data });
  } catch (error) {
    console.error("Mines API error:", error);
    return res.status(500).json({ error: "Game server error" });
  }
}

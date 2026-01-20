// Cloudflare Worker (module worker)
// Routes:
//  - POST /chat   (Gemini JSON + D1 history + memory)
//  - POST /tts    (ElevenLabs MP3 STREAM)

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    // CORS preflight
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders(request) });
    }

    if (isRateLimitedSafe(request)) {
      return new Response("Too Many Requests", { status: 429 });
    }

    const isChat = url.pathname === "/chat";
    const isTts = url.pathname === "/tts";

    if (!isChat && !isTts) return json({ error: "Not found" }, 404, request);
    if (request.method !== "POST") return json({ error: "Method not allowed" }, 405, request);

    // ---- Simple Bearer auth (client -> worker) ----
    const auth = request.headers.get("Authorization") || "";
    const expected = `Bearer ${env.APP_AUTH_TOKEN || ""}`;
    if (!env.APP_AUTH_TOKEN || auth !== expected) {
      return json({ error: "Unauthorized" }, 401, request);
    }

    // -----------------------------
    // ✅ /tts  (ElevenLabs) — STREAM THROUGH (no buffering)
    // -----------------------------
    if (isTts) {
      const input = await request.json().catch(() => null);
      if (!input || typeof input.text !== "string" || input.text.trim().length === 0) {
        return json(
          { error: "Bad request. Expected JSON: { text: string, emotion?: string, speed?: number }" },
          400,
          request
        );
      }

      if (!env.ELEVENLABS_API_KEY) return json({ error: "Missing ELEVENLABS_API_KEY env var" }, 500, request);

      const voiceId = (input.voiceId && String(input.voiceId).trim()) || env.ELEVENLABS_VOICE_ID;
      const modelId =
        (input.modelId && String(input.modelId).trim()) ||
        env.ELEVENLABS_MODEL_ID ||
        "eleven_multilingual_v2";

      if (!voiceId) return json({ error: "Missing ELEVENLABS_VOICE_ID env var (or pass voiceId)" }, 500, request);

      const text = input.text.trim();
      const emotion = typeof input.emotion === "string" ? input.emotion : "Neutral";
      const speed = Number.isFinite(Number(input.speed)) ? Number(input.speed) : 1.0;

      const stability = emotionToStability(emotion);
      const similarityBoost =
        Number.isFinite(Number(input.similarityBoost))
          ? Number(input.similarityBoost)
          : (Number.isFinite(Number(env.ELEVEN_SIMILARITY_BOOST)) ? Number(env.ELEVEN_SIMILARITY_BOOST) : 0.85);

      const endpoint = `https://api.elevenlabs.io/v1/text-to-speech/${encodeURIComponent(voiceId)}/stream`;

      const body = {
        text,
        model_id: modelId,
        voice_settings: {
          stability,
          similarity_boost: similarityBoost,
          use_speaker_boost: true,
        },
      };

      const res = await fetch(endpoint, {
        method: "POST",
        headers: {
          "xi-api-key": env.ELEVENLABS_API_KEY,
          "Content-Type": "application/json",
          "Accept": "audio/mpeg",
        },
        body: JSON.stringify(body),
      });

      if (!res.ok) {
        let errText = "";
        try { errText = await res.text(); } catch {}
        console.warn(`⚠️ ElevenLabs HTTP ${res.status}: ${errText.slice(0, 300)}`);
        return json({ error: "ElevenLabs error", status: res.status, details: errText || "(no body)" }, 502, request);
      }

      const headers = new Headers();
      headers.set("Content-Type", "audio/mpeg");
      headers.set("Cache-Control", "no-store");

      const cors = corsHeaders(request);
      for (const [k, v] of Object.entries(cors)) headers.set(k, v);

      headers.set("X-Yuna-Emotion", String(emotion));
      headers.set("X-Yuna-Speed", String(speed));

      return new Response(res.body, { status: 200, headers });
    }

    // -----------------------------
    // ✅ /chat  (Gemini + D1)
    // -----------------------------
    const chatStart = Date.now();

    const input = await request.json().catch(() => null);
    if (!input || typeof input.message !== "string" || input.message.trim().length === 0) {
      return json({ error: "Bad request. Expected JSON: { userId, message, conversationId?, ... }" }, 400, request);
    }

    // ✅ REQUIRED: userId (client üretip kalıcı saklayacak)
    const userId = typeof input.userId === "string" ? input.userId.trim() : "";
    if (!userId) {
      return json({ error: "Missing userId. Send { userId: string } with every /chat request." }, 400, request);
    }

    // conversationId yoksa üret (client bunu saklamalı)
    let conversationId = typeof input.conversationId === "string" ? input.conversationId.trim() : "";
    if (!conversationId) conversationId = crypto.randomUUID();

    // client küçük persona override gönderebilir (tam system prompt DEĞİL)
    const persona = sanitizePersona(input.persona || {});
    const assistantName = persona.assistantName || (env.DEFAULT_ASSISTANT_NAME || "Yuna");

    const userMessage = input.message.trim();
    const now = Date.now();

    // ✅ D1 zorunlu
    if (!env.DB) {
      return json({ error: "Missing D1 binding. Add D1 binding with Variable name = DB." }, 500, request);
    }

    // ---- Upsert user ----
    await env.DB.prepare(
      `INSERT INTO users (user_id, created_at, last_seen_at, display_name, locale, timezone)
       VALUES (?, ?, ?, ?, ?, ?)
       ON CONFLICT(user_id) DO UPDATE SET
         last_seen_at=excluded.last_seen_at,
         display_name=COALESCE(excluded.display_name, users.display_name),
         locale=COALESCE(excluded.locale, users.locale),
         timezone=COALESCE(excluded.timezone, users.timezone)`
    )
      .bind(
        userId,
        now,
        now,
        typeof input.displayName === "string" ? input.displayName.trim() : null,
        typeof input.locale === "string" ? input.locale.trim() : null,
        typeof input.timezone === "string" ? input.timezone.trim() : null
      )
      .run();

    // ---- Upsert conversation ----
    await env.DB.prepare(
      `INSERT INTO conversations (conversation_id, user_id, created_at, last_active_at, title)
       VALUES (?, ?, ?, ?, ?)
       ON CONFLICT(conversation_id) DO UPDATE SET
         last_active_at=excluded.last_active_at`
    )
      .bind(conversationId, userId, now, now, null)
      .run();

    // ---- Store user message ----
    await env.DB.prepare(
      `INSERT INTO messages (conversation_id, role, content, created_at) VALUES (?, ?, ?, ?)`
    )
      .bind(conversationId, "user", userMessage, now)
      .run();

    // ---- Load memory (user_memory) ----
    const memRows = await env.DB.prepare(
      `SELECT key, value, confidence FROM user_memory WHERE user_id=? ORDER BY updated_at DESC LIMIT 50`
    )
      .bind(userId)
      .all();

    const memoryBlock = buildMemoryBlock(memRows?.results || []);

    // ---- Load recent messages for this conversation (last 12 turns) ----
    const recent = await env.DB.prepare(
      `SELECT role, content FROM messages
       WHERE conversation_id=?
       ORDER BY created_at DESC
       LIMIT ?`
    )
      .bind(conversationId, 12)
      .all();

    // DB DESC geliyor; Gemini için chronologic (old->new) çevirelim
    const history = (recent?.results || []).reverse().map((r) => ({
      role: r.role === "assistant" ? "assistant" : "user",
      content: String(r.content || ""),
    }));

    // ---- Gemini ----
    if (!env.GEMINI_API_KEY) return json({ error: "Missing GEMINI_API_KEY env var" }, 500, request);

    const model = env.GEMINI_MODEL || "gemini-2.5-flash";
    const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(
      model
    )}:generateContent?key=${encodeURIComponent(env.GEMINI_API_KEY)}`;

    const systemPrompt = buildSystemPrompt({
      assistantName,
      memoryBlock,
      personaStyle: persona.style, // optional
    });

    const schema = buildYunaSchema();

    const geminiStart = Date.now();

    const payload = {
      system_instruction: { parts: [{ text: systemPrompt }] },
      contents: [
        ...historyToGemini(history),
        { role: "user", parts: [{ text: userMessage }] },
      ],
      generationConfig: {
        responseMimeType: "application/json",
        responseSchema: schema,
        temperature: 0.6,
        topP: 0.9,
        maxOutputTokens: 160,
        thinkingConfig: { thinkingBudget: 32 },
      },
    };

    const res = await fetch(endpoint, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });

    const data = await res.json().catch(() => null);
    const geminiMs = Date.now() - geminiStart;

    let parsed = null;

    if (res.ok && data) {
      const text = extractGeminiText(data);
      let obj = safeParseJson(text);
      if (typeof obj === "string") obj = safeParseJson(obj);
      if (obj && isValidYunaResponse(obj)) parsed = normalize(obj);
    }

    if (!parsed) {
      parsed = { text: fallbackText(userMessage), action: "OnlyTalk", emotion: "Neutral", speed: 1.0 };
    }

    // ---- Store assistant message ----
    await env.DB.prepare(
      `INSERT INTO messages (conversation_id, role, content, created_at) VALUES (?, ?, ?, ?)`
    )
      .bind(conversationId, "assistant", parsed.text, Date.now())
      .run();

    // ---- Optional: memory extractor (basit, güvenli) ----
    // Şimdilik sadece displayName gibi küçük bir şeyi yakalayalım.
    // Sonra bunu gelişmiş yapacağız (ayrı bir "memory update" adımı).
    await maybeSaveDisplayName(env.DB, userId, input.displayName, now);

    const totalMs = Date.now() - chatStart;

    return jsonWithHeaders(
      {
        ...parsed,
        conversationId,
        assistantName,
      },
      200,
      request,
      {
        "X-Chat-Ms": String(totalMs),
        "X-Gemini-Ms": String(geminiMs),
      }
    );
  },
};

// ---------------- Helpers ----------------

function sanitizePersona(p) {
  // Client’ın komple system prompt göndermesine izin vermiyoruz.
  // Sadece küçük, whitelist ayarlar.
  const out = {};
  if (p && typeof p === "object") {
    if (typeof p.assistantName === "string") {
      const name = p.assistantName.trim().slice(0, 24);
      // çok “garip” karakterleri temizle
      out.assistantName = name.replace(/[^\p{L}\p{N}\s._-]/gu, "");
    }
    if (typeof p.style === "string") {
      out.style = p.style.trim().slice(0, 120);
    }
  }
  return out;
}

function buildSystemPrompt({ assistantName, memoryBlock, personaStyle }) {
  // memoryBlock boş olabilir; sorun değil
  const styleLine = personaStyle ? `Style hints: ${personaStyle}\n` : "";

  return `
You are ${assistantName}, an AI friend.

You MUST respond ONLY with a single JSON object.
No markdown. No code fences. No extra keys. No commentary.

Return EXACTLY this JSON shape:
{
  "text": string (min 1 character),
  "action": one of ["Dance","Turn","Wave","Jump","Clap","Kiss","OnlyTalk"],
  "emotion": one of ["Neutral","Happy","Joy","Excited","Calm","Sad","Angry","Confused","Surprised","Flirty","Cute","Pouty"],
  "speed": number between 0.9 and 1.1
}

Rules:
- Always include all 4 keys.
- "text" is what ${assistantName} says to the user.
- If user asks for an action you cannot do, choose "OnlyTalk".
- Keep "text" concise and natural.
${styleLine}
${memoryBlock ? `User memory:\n${memoryBlock}\n` : ""}
`.trim();
}

function buildYunaSchema() {
  return {
    type: "OBJECT",
    properties: {
      text: { type: "STRING", minLength: 1 },
      action: { type: "STRING", enum: ["Dance","Turn","Wave","Jump","Clap","Kiss","OnlyTalk"] },
      emotion: { type: "STRING", enum: ["Neutral","Happy","Joy","Excited","Calm","Sad","Angry","Confused","Surprised","Flirty","Cute","Pouty"] },
      speed: { type: "NUMBER", minimum: 0.9, maximum: 1.1 },
    },
    required: ["text","action","emotion","speed"],
    propertyOrdering: ["text","action","emotion","speed"],
  };
}

function buildMemoryBlock(rows) {
  // rows: [{key,value,confidence}]
  if (!Array.isArray(rows) || rows.length === 0) return "";
  // çok uzamasın
  const lines = [];
  for (const r of rows) {
    const k = String(r.key || "").trim();
    const v = String(r.value || "").trim();
    if (!k || !v) continue;
    // sadece kısa tut
    lines.push(`- ${k}: ${v}`);
    if (lines.length >= 18) break;
  }
  return lines.join("\n");
}

function historyToGemini(history) {
  const slice = Array.isArray(history) ? history.slice(-12) : [];
  return slice
    .filter((m) => m && (m.role === "user" || m.role === "assistant") && typeof m.content === "string")
    .map((m) => ({
      role: m.role === "assistant" ? "model" : "user",
      parts: [{ text: m.content }],
    }));
}

function extractGeminiText(data) {
  const parts = data?.candidates?.[0]?.content?.parts;
  if (!Array.isArray(parts)) return "";
  return String(parts.map((p) => p?.text || "").join("")).trim();
}

function safeParseJson(text) {
  if (text == null) return null;
  let s = String(text).trim();
  s = s.replace(/^```json\s*/i, "");
  s = s.replace(/^```\s*/i, "");
  s = s.replace(/```$/i, "").trim();

  const firstBrace = s.indexOf("{");
  const lastBrace = s.lastIndexOf("}");
  if (firstBrace !== -1 && lastBrace !== -1 && lastBrace > firstBrace) {
    s = s.slice(firstBrace, lastBrace + 1);
  }

  try { return JSON.parse(s); } catch { return null; }
}

function isValidYunaResponse(obj) {
  const actions = ["Dance","Turn","Wave","Jump","Clap","Kiss","OnlyTalk"];
  const emotions = ["Neutral","Happy","Joy","Excited","Calm","Sad","Angry","Confused","Surprised","Flirty","Cute","Pouty"];

  if (!obj || typeof obj !== "object" || Array.isArray(obj)) return false;
  if (typeof obj.text !== "string" || obj.text.trim().length < 1) return false;
  if (typeof obj.action !== "string" || !actions.includes(obj.action)) return false;
  if (typeof obj.emotion !== "string" || !emotions.includes(obj.emotion)) return false;

  const sp = Number(obj.speed);
  if (!Number.isFinite(sp) || sp < 0.9 || sp > 1.1) return false;

  const keys = Object.keys(obj).sort();
  const required = ["action","emotion","speed","text"].sort();
  if (keys.length !== required.length) return false;
  for (let i = 0; i < required.length; i++) if (keys[i] !== required[i]) return false;

  return true;
}

function normalize(obj) {
  const speed = clamp(Number(obj.speed), 0.9, 1.1);
  return {
    text: String(obj.text).trim(),
    action: obj.action,
    emotion: obj.emotion,
    speed: Math.round(speed * 1000) / 1000,
  };
}

function clamp(n, a, b) { return Math.max(a, Math.min(b, n)); }

function fallbackText(userMessage) {
  if (userMessage && userMessage.length > 0) return "I’m here with you. Tell me more.";
  return "I’m here with you.";
}

function corsHeaders(request) {
  const origin = request.headers.get("Origin") || "*";
  return {
    "Access-Control-Allow-Origin": origin,
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, Authorization",
    "Access-Control-Max-Age": "86400",
  };
}

function json(obj, status, request) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", ...corsHeaders(request) },
  });
}

function jsonWithHeaders(obj, status, request, extraHeaders) {
  const base = { "Content-Type": "application/json; charset=utf-8", ...corsHeaders(request) };
  return new Response(JSON.stringify(obj), { status, headers: { ...base, ...extraHeaders } });
}

// ---------------- ElevenLabs helpers ----------------
function emotionToStability(emotion) {
  switch (String(emotion || "Neutral")) {
    case "Happy": return 0.35;
    case "Joy": return 0.30;
    case "Excited": return 0.22;
    case "Flirty": return 0.40;
    case "Cute": return 0.45;
    case "Pouty": return 0.50;
    case "Sad": return 0.65;
    case "Angry": return 0.42;
    case "Confused": return 0.48;
    case "Surprised": return 0.28;
    case "Calm": return 0.55;
    case "Neutral":
    default: return 0.50;
  }
}

// ---------------- Rate limit ----------------
const ipHits = new Map();
function getClientIp(request) {
  return request.headers.get("CF-Connecting-IP") || request.headers.get("X-Forwarded-For")?.split(",")[0] || "unknown";
}
function isRateLimitedSafe(request) {
  try {
    const ip = getClientIp(request);
    const now = Date.now();
    const entry = ipHits.get(ip) || { count: 0, ts: now };
    if (now - entry.ts > 60_000) { entry.count = 1; entry.ts = now; } else { entry.count++; }
    ipHits.set(ip, entry);
    if (ipHits.size > 1000) ipHits.clear();
    return entry.count > 20;
  } catch {
    return false;
  }
}

// ---------------- Minimal memory write (optional) ----------------
async function maybeSaveDisplayName(DB, userId, displayName, now) {
  if (typeof displayName !== "string") return;
  const v = displayName.trim();
  if (!v) return;

  // user_memory key: display_name
  await DB.prepare(
    `INSERT INTO user_memory (user_id, key, value, confidence, updated_at)
     VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(user_id, key) DO UPDATE SET
       value=excluded.value,
       confidence=MAX(user_memory.confidence, excluded.confidence),
       updated_at=excluded.updated_at`
  )
    .bind(userId, "display_name", v.slice(0, 80), 0.9, now)
    .run();
}

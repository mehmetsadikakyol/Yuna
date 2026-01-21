// Cloudflare Worker (module worker)
// Routes:
//  - POST /chat        (Gemini JSON + D1 history + memory)
//  - POST /tts         (ElevenLabs MP3 STREAM)
//  - POST /user/forget (Delete user_memory + conversations + messages for a user)
//
// Latency improvements applied:
//  (1) ctx.waitUntil(...) for non-critical DB writes
//  (2) Promise.all for parallel DB reads
//  (3) Smaller Gemini workload (less history/memory + lower thinkingBudget)

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);

    // CORS preflight
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders(request) });
    }

    if (isRateLimitedSafe(request)) {
      return new Response("Too Many Requests", { status: 429 });
    }

    const path = url.pathname;
    const isChat = path === "/chat";
    const isTts = path === "/tts";
    const isForget = path === "/user/forget";

    if (!isChat && !isTts && !isForget) return json({ error: "Not found" }, 404, request);
    if (request.method !== "POST") return json({ error: "Method not allowed" }, 405, request);

    // ---- Simple Bearer auth (client -> worker) ----
    const auth = request.headers.get("Authorization") || "";
    const expected = `Bearer ${env.APP_AUTH_TOKEN || ""}`;
    if (!env.APP_AUTH_TOKEN || auth !== expected) {
      return json({ error: "Unauthorized" }, 401, request);
    }

    // ✅ D1 zorunlu (chat + forget)
    if ((isChat || isForget) && !env.DB) {
      return json({ error: "Missing D1 binding. Add D1 binding with Variable name = DB." }, 500, request);
    }

    // -----------------------------
    // ✅ /user/forget  (Forget Me)
    // -----------------------------
    if (isForget) {
      const input = await request.json().catch(() => null);
      const userId = typeof input?.userId === "string" ? input.userId.trim() : "";
      if (!userId) return json({ error: "Missing userId" }, 400, request);

      const now = Date.now();

      // Keep it simple + safe (sequential)
      await env.DB.prepare(`DELETE FROM user_memory WHERE user_id=?`).bind(userId).run();
      await env.DB.prepare(
        `DELETE FROM messages
         WHERE conversation_id IN (SELECT conversation_id FROM conversations WHERE user_id=?)`
      ).bind(userId).run();
      await env.DB.prepare(`DELETE FROM conversations WHERE user_id=?`).bind(userId).run();

      return json({ ok: true, userId, ts: now }, 200, request);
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

    const userId = typeof input.userId === "string" ? input.userId.trim() : "";
    if (!userId) {
      return json({ error: "Missing userId. Send { userId: string } with every /chat request." }, 400, request);
    }

    let conversationId = typeof input.conversationId === "string" ? input.conversationId.trim() : "";
    if (!conversationId) conversationId = crypto.randomUUID();

    const persona = sanitizePersona(input.persona || {});
    const assistantName = persona.assistantName || (env.DEFAULT_ASSISTANT_NAME || "Yuna");

    const userMessage = input.message.trim();
    const now = Date.now();

    // ---- Upsert user (keep sync; conversation may FK to users) ----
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

    // (1) + (2) + (3) LATENCY WORK:
    // - Fast local extraction now (so the model can use it immediately),
    // - DB writes are deferred with ctx.waitUntil(),
    // - Memory + history reads run in parallel with Promise.all.

    const extracted = extractMemoryFromTextLocal(userMessage);

    // Defer DB memory writes (non-blocking)
    // NOTE: This keeps UX good: model can use extracted memory immediately (below),
    // while DB eventually catches up.
    if (ctx && typeof ctx.waitUntil === "function") {
      ctx.waitUntil(persistExtractedMemory(env.DB, userId, extracted, input?.displayName, now));
    } else {
      // Fallback if ctx not available (should be available in module workers)
      await persistExtractedMemory(env.DB, userId, extracted, input?.displayName, now);
    }

    // ---- Load memory + recent messages in parallel ----
    const HISTORY_LIMIT = Number.isFinite(Number(env.HISTORY_LIMIT)) ? Number(env.HISTORY_LIMIT) : 12; // was 12
    const MEMORY_LIMIT = Number.isFinite(Number(env.MEMORY_LIMIT)) ? Number(env.MEMORY_LIMIT) : 80;   // was 80

    const memQuery = env.DB.prepare(
      `SELECT key, value, confidence FROM user_memory WHERE user_id=? ORDER BY updated_at DESC LIMIT ?`
    ).bind(userId, MEMORY_LIMIT).all();

    const historyQuery = env.DB.prepare(
      `SELECT role, content FROM messages
       WHERE conversation_id=?
       ORDER BY created_at DESC
       LIMIT ?`
    ).bind(conversationId, HISTORY_LIMIT).all();

    const [memRows, recent] = await Promise.all([memQuery, historyQuery]);

    // Merge DB memory + extracted memory for THIS response
    // (so "my name is ..." is usable immediately even if DB write is deferred)
    const mergedMemRows = mergeMemoryRows(memRows?.results || [], extracted);

    const memoryBlock = buildMemoryBlock(mergedMemRows);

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
      personaStyle: persona.style,
    });

    const schema = buildYunaSchema();

    const geminiStart = Date.now();

    // (3) Smaller/cheaper generation config
    const thinkingBudget =
      Number.isFinite(Number(env.GEMINI_THINKING_BUDGET)) ? Number(env.GEMINI_THINKING_BUDGET) : 16; // was 32
    const maxOut =
      Number.isFinite(Number(env.GEMINI_MAX_OUTPUT_TOKENS)) ? Number(env.GEMINI_MAX_OUTPUT_TOKENS) : 160; // was 160

    const payload = {
      system_instruction: { parts: [{ text: systemPrompt }] },
      contents: [...historyToGemini(history)],
      generationConfig: {
        responseMimeType: "application/json",
        responseSchema: schema,
        temperature: 0.55,
        topP: 0.9,
        maxOutputTokens: maxOut,
        thinkingConfig: { thinkingBudget },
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

    // ---- Store assistant message (sync; keeps convo consistent) ----
    await env.DB.prepare(
      `INSERT INTO messages (conversation_id, role, content, created_at) VALUES (?, ?, ?, ?)`
    )
      .bind(conversationId, "assistant", parsed.text, Date.now())
      .run();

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
        "X-History-Limit": String(HISTORY_LIMIT),
        "X-Memory-Limit": String(MEMORY_LIMIT),
        "X-Thinking-Budget": String(thinkingBudget),
      }
    );
  },
};

// ---------------- Helpers ----------------

function sanitizePersona(p) {
  const out = {};
  if (p && typeof p === "object") {
    if (typeof p.assistantName === "string") {
      const name = p.assistantName.trim().slice(0, 24);
      out.assistantName = name.replace(/[^\p{L}\p{N}\s._-]/gu, "");
    }
    if (typeof p.style === "string") {
      out.style = p.style.trim().slice(0, 120);
    }
  }
  return out;
}

function buildSystemPrompt({ assistantName, memoryBlock, personaStyle }) {
  const styleLine = personaStyle ? `Style hints: ${personaStyle}\n` : "";

  return `
You are ${assistantName}, an AI friend.

You have TWO kinds of context:
1) Short-term: this conversation's recent messages.
2) Long-term: "User memory" below. This memory persists across NEW chats.
If memory contains the user's name or preferences, you MUST use it naturally.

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
- NEVER say "I don't remember anything" if User memory contains relevant facts.
${styleLine}
${memoryBlock ? `User memory:\n${memoryBlock}\n` : "User memory: (empty)\n"}
`.trim();
}

function buildYunaSchema() {
  return {
    type: "OBJECT",
    properties: {
      text: { type: "STRING", minLength: 1 },
      action: { type: "STRING", enum: ["Dance", "Turn", "Wave", "Jump", "Clap", "Kiss", "OnlyTalk"] },
      emotion: {
        type: "STRING",
        enum: ["Neutral", "Happy", "Joy", "Excited", "Calm", "Sad", "Angry", "Confused", "Surprised", "Flirty", "Cute", "Pouty"],
      },
      speed: { type: "NUMBER", minimum: 0.9, maximum: 1.1 },
    },
    required: ["text", "action", "emotion", "speed"],
    propertyOrdering: ["text", "action", "emotion", "speed"],
  };
}

function buildMemoryBlock(rows) {
  if (!Array.isArray(rows) || rows.length === 0) return "";
  const lines = [];
  for (const r of rows) {
    const k = String(r.key || "").trim();
    const v = String(r.value || "").trim();
    if (!k || !v) continue;

    // Keep the prompt small (latency + cost)
    if (k === "likes" && v.length > 140) {
      lines.push(`- ${k}: ${v.slice(0, 140)}…`);
    } else {
      lines.push(`- ${k}: ${v}`);
    }

    if (lines.length >= 10) break; // was 18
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
  const actions = ["Dance", "Turn", "Wave", "Jump", "Clap", "Kiss", "OnlyTalk"];
  const emotions = ["Neutral", "Happy", "Joy", "Excited", "Calm", "Sad", "Angry", "Confused", "Surprised", "Flirty", "Cute", "Pouty"];

  if (!obj || typeof obj !== "object" || Array.isArray(obj)) return false;
  if (typeof obj.text !== "string" || obj.text.trim().length < 1) return false;
  if (typeof obj.action !== "string" || !actions.includes(obj.action)) return false;
  if (typeof obj.emotion !== "string" || !emotions.includes(obj.emotion)) return false;

  const sp = Number(obj.speed);
  if (!Number.isFinite(sp) || sp < 0.9 || sp > 1.1) return false;

  const keys = Object.keys(obj).sort();
  const required = ["action", "emotion", "speed", "text"].sort();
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

// ---------------- Memory (local extract + async persist) ----------------

// Extract immediately (so the model can use it in the SAME response)
// Returns object like: { name?: string, likesAdd?: string }
function extractMemoryFromTextLocal(text) {
  const out = { name: "", likesAdd: "" };

  if (typeof text !== "string") return out;
  const s = text.trim();
  if (!s) return out;

  // NAME patterns (English-only here, same as yours)
  const nameMatch =
    s.match(/\bmy name is\s+([A-Za-z][A-Za-z'\- ]{0,30})\b/i) ||
    s.match(/\bcall me\s+([A-Za-z][A-Za-z'\- ]{0,30})\b/i) ||
    s.match(/\bi am\s+([A-Za-z][A-Za-z'\- ]{0,30})\b/i) ||
    s.match(/\bi'm\s+([A-Za-z][A-Za-z'\- ]{0,30})\b/i);

  if (nameMatch && nameMatch[1]) {
    const name = nameMatch[1].trim().split(/\s+/).slice(0, 3).join(" ");
    if (name && name.length <= 32) out.name = name;
  }

  // LIKES patterns
  const likeMatch =
    s.match(/\bi like\s+(.{1,60})$/i) ||
    s.match(/\bi love\s+(.{1,60})$/i) ||
    s.match(/\bmy favorite\s+([a-z ]{2,20})\s+is\s+(.{1,40})\b/i);

  if (likeMatch) {
    let value = "";
    if (likeMatch.length >= 3 && likeMatch[2]) {
      value = `${likeMatch[1].trim()}: ${likeMatch[2].trim()}`;
    } else if (likeMatch[1]) {
      value = likeMatch[1].trim();
    }

    value = value.replace(/[.?!]+$/, "").trim();
    if (value) out.likesAdd = value;
  }

  return out;
}

// Merge DB memory rows with extracted fields for THIS response
function mergeMemoryRows(dbRows, extracted) {
  const rows = Array.isArray(dbRows) ? dbRows.slice() : [];

  // Helper: upsert-like on array by key
  function setRow(key, value, confidence) {
    if (!key || !value) return;
    const idx = rows.findIndex((r) => String(r.key) === key);
    if (idx >= 0) {
      rows[idx] = { ...rows[idx], key, value, confidence: Math.max(Number(rows[idx].confidence || 0), confidence) };
    } else {
      rows.unshift({ key, value, confidence });
    }
  }

  if (extracted?.name) setRow("name", extracted.name, 0.95);

  if (extracted?.likesAdd) {
    // merge with existing likes in rows (no DB read needed)
    const existing = rows.find((r) => String(r.key) === "likes");
    const prev = existing?.value ? String(existing.value) : "";
    const merged = mergeUniqueList(prev, extracted.likesAdd);
    setRow("likes", merged.slice(0, 200), 0.75);
  }

  return rows;
}

// Defer DB writes
async function persistExtractedMemory(DB, userId, extracted, displayName, now) {
  // Always safe-guard
  try {
    // name
    if (extracted?.name) {
      await upsertMemory(DB, userId, "name", extracted.name, 0.95, now);
    }

    // likes (needs merge with existing DB value to avoid clobber)
    if (extracted?.likesAdd) {
      const existing = await DB.prepare(
        `SELECT value FROM user_memory WHERE user_id=? AND key=? LIMIT 1`
      ).bind(userId, "likes").first();

      const prev = existing?.value ? String(existing.value) : "";
      const merged = mergeUniqueList(prev, extracted.likesAdd);
      await upsertMemory(DB, userId, "likes", merged.slice(0, 200), 0.75, now);
    }

    // displayName capture (optional)
    if (typeof displayName === "string") {
      const v = displayName.trim();
      if (v) {
        await upsertMemory(DB, userId, "display_name", v.slice(0, 80), 0.9, now);
      }
    }
  } catch (e) {
    console.warn("[persistExtractedMemory] warning:", e?.message || String(e));
  }
}

function mergeUniqueList(prev, next) {
  const items = new Set(
    String(prev || "")
      .split(" | ")
      .map((x) => x.trim())
      .filter(Boolean)
  );
  const n = String(next || "").trim();
  if (n) items.add(n);
  return Array.from(items).slice(-6).join(" | ");
}

async function upsertMemory(DB, userId, key, value, confidence, now) {
  await DB.prepare(
    `INSERT INTO user_memory (user_id, key, value, confidence, updated_at)
     VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(user_id, key) DO UPDATE SET
       value=excluded.value,
       confidence=MAX(user_memory.confidence, excluded.confidence),
       updated_at=excluded.updated_at`
  )
    .bind(userId, key, value, confidence, now)
    .run();
}

// server.js
import express from "express";
import crypto from "crypto";

import {
  nowMs,
  nowMsStr,
  upsertUser,
  upsertConversation,
  putMessage,
  getRecentMessages,
  getUserMemory,
  getMemoryItem,
  upsertMemory,
  forgetUserEverywhere,
} from "./src/ddb.js";

const app = express();
app.use(express.json({ limit: "1mb" }));

const PORT = process.env.PORT || 3000;

// ---------- CORS ----------
app.use((req, res, next) => {
  const origin = req.headers.origin || "*";
  res.setHeader("Access-Control-Allow-Origin", origin);
  res.setHeader("Vary", "Origin");
  res.setHeader("Access-Control-Allow-Methods", "POST, OPTIONS, GET");
  res.setHeader("Access-Control-Allow-Headers", "Content-Type, Authorization");
  res.setHeader("Access-Control-Max-Age", "86400");
  if (req.method === "OPTIONS") return res.status(204).send("");
  next();
});

// ---------- Simple rate limit (in-memory) ----------
const ipHits = new Map();
function getClientIp(req) {
  const xf = req.headers["x-forwarded-for"];
  if (typeof xf === "string" && xf.length) return xf.split(",")[0].trim();
  return req.socket?.remoteAddress || "unknown";
}
function isRateLimited(req) {
  try {
    const ip = getClientIp(req);
    const now = Date.now();
    const entry = ipHits.get(ip) || { count: 0, ts: now };
    if (now - entry.ts > 60_000) {
      entry.count = 1;
      entry.ts = now;
    } else {
      entry.count++;
    }
    ipHits.set(ip, entry);
    if (ipHits.size > 2000) ipHits.clear();
    return entry.count > 20;
  } catch {
    return false;
  }
}

// ---------- Bearer auth middleware ----------
function requireBearer(req, res, next) {
  const token = process.env.APP_AUTH_TOKEN || "";
  const auth = req.headers.authorization || "";
  const expected = `Bearer ${token}`;
  if (!token || auth !== expected) return res.status(401).json({ error: "Unauthorized" });
  next();
}

app.get("/health", (req, res) => res.status(200).send("ok"));

// -----------------------------
// ✅ /user/forget
// -----------------------------
app.post("/user/forget", requireBearer, async (req, res) => {
  if (isRateLimited(req)) return res.status(429).send("Too Many Requests");

  const userId = typeof req.body?.userId === "string" ? req.body.userId.trim() : "";
  if (!userId) return res.status(400).json({ error: "Missing userId" });

  const ts = Date.now();
  await forgetUserEverywhere(userId);
  return res.status(200).json({ ok: true, userId, ts });
});

// -----------------------------
// ✅ /tts (ElevenLabs STREAM THROUGH)
// -----------------------------
app.post("/tts", requireBearer, async (req, res) => {
  if (isRateLimited(req)) return res.status(429).send("Too Many Requests");

  const input = req.body;
  if (!input || typeof input.text !== "string" || input.text.trim().length === 0) {
    return res.status(400).json({
      error: "Bad request. Expected JSON: { text: string, emotion?: string, speed?: number }",
    });
  }

  const apiKey = process.env.ELEVENLABS_API_KEY || "";
  if (!apiKey) return res.status(500).json({ error: "Missing ELEVENLABS_API_KEY env var" });

  const voiceId = (input.voiceId && String(input.voiceId).trim()) || process.env.ELEVENLABS_VOICE_ID;
  const modelId =
    (input.modelId && String(input.modelId).trim()) ||
    process.env.ELEVENLABS_MODEL_ID ||
    "eleven_multilingual_v2";

  if (!voiceId) return res.status(500).json({ error: "Missing ELEVENLABS_VOICE_ID env var (or pass voiceId)" });

  const text = input.text.trim();
  const emotion = typeof input.emotion === "string" ? input.emotion : "Neutral";
  const speed = Number.isFinite(Number(input.speed)) ? Number(input.speed) : 1.0;

  const stability = emotionToStability(emotion);
  const similarityBoost = Number.isFinite(Number(input.similarityBoost))
    ? Number(input.similarityBoost)
    : (Number.isFinite(Number(process.env.ELEVEN_SIMILARITY_BOOST)) ? Number(process.env.ELEVEN_SIMILARITY_BOOST) : 0.85);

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

  const r = await fetch(endpoint, {
    method: "POST",
    headers: {
      "xi-api-key": apiKey,
      "Content-Type": "application/json",
      Accept: "audio/mpeg",
    },
    body: JSON.stringify(body),
  });

  if (!r.ok) {
    const errText = await r.text().catch(() => "");
    return res.status(502).json({ error: "ElevenLabs error", status: r.status, details: errText || "(no body)" });
  }

  res.setHeader("Content-Type", "audio/mpeg");
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Yuna-Emotion", String(emotion));
  res.setHeader("X-Yuna-Speed", String(speed));

  // stream response body
  if (!r.body) return res.status(502).json({ error: "ElevenLabs stream missing" });

  const reader = r.body.getReader();
  res.on("close", () => {
    try { reader.cancel(); } catch {}
  });

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    res.write(Buffer.from(value));
  }
  res.end();
});

// -----------------------------
// ✅ /chat (Gemini + DynamoDB)
// -----------------------------
app.post("/chat", requireBearer, async (req, res) => {
  if (isRateLimited(req)) return res.status(429).send("Too Many Requests");

  const chatStart = Date.now();
  const input = req.body;

  if (!input || typeof input.message !== "string" || input.message.trim().length === 0) {
    return res.status(400).json({ error: "Bad request. Expected JSON: { userId, message, conversationId?, ... }" });
  }

  const userId = typeof input.userId === "string" ? input.userId.trim() : "";
  if (!userId) return res.status(400).json({ error: "Missing userId. Send { userId: string } with every /chat request." });

  let conversationId = typeof input.conversationId === "string" ? input.conversationId.trim() : "";
  if (!conversationId) conversationId = crypto.randomUUID();

  const persona = sanitizePersona(input.persona || {});
  const assistantName = persona.assistantName || (process.env.DEFAULT_ASSISTANT_NAME || "Yuna");

  const userMessage = input.message.trim();
  const now = nowMs();
  const createdAtStr = nowMsStr();

  // ---- Upsert user + conversation + store user message (sync) ----
  await upsertUser({
    userId,
    displayName: typeof input.displayName === "string" ? input.displayName.trim() : null,
    locale: typeof input.locale === "string" ? input.locale.trim() : null,
    timezone: typeof input.timezone === "string" ? input.timezone.trim() : null,
  });

  await upsertConversation({ userId, conversationId, title: null });

  await putMessage({
    conversationId,
    role: "user",
    content: userMessage,
    createdAtStr,
  });

  // ---- Fast local extraction now ----
  const extracted = extractMemoryFromTextLocal(userMessage);

  // ---- Defer memory writes (non-critical) ----
  // Worker'daki ctx.waitUntil yerine: "arkaya at" (await etmeden)
  setImmediate(() => {
    persistExtractedMemoryDDB(userId, extracted, input?.displayName, now).catch(() => {});
  });

  // ---- Load memory + recent messages in parallel ----
  const HISTORY_LIMIT = Number.isFinite(Number(process.env.HISTORY_LIMIT)) ? Number(process.env.HISTORY_LIMIT) : 12;
  const MEMORY_LIMIT = Number.isFinite(Number(process.env.MEMORY_LIMIT)) ? Number(process.env.MEMORY_LIMIT) : 80;

  const [memRows, historyRows] = await Promise.all([
    getUserMemory(userId, MEMORY_LIMIT),
    getRecentMessages(conversationId, HISTORY_LIMIT),
  ]);

  const mergedMem = mergeMemoryRows(memRows || [], extracted);
  const memoryBlock = buildMemoryBlock(mergedMem);

  const history = (historyRows || []).map((r) => ({
    role: r.role === "assistant" ? "assistant" : "user",
    content: String(r.content || ""),
  }));

  // ---- Gemini ----
  const gemKey = process.env.GEMINI_API_KEY || "";
  if (!gemKey) return res.status(500).json({ error: "Missing GEMINI_API_KEY env var" });

  const model = process.env.GEMINI_MODEL || "gemini-2.5-flash";
  const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(gemKey)}`;

  const systemPrompt = buildSystemPrompt({
    assistantName,
    memoryBlock,
    personaStyle: persona.style,
  });

  const schema = buildYunaSchema();

  const thinkingBudget = Number.isFinite(Number(process.env.GEMINI_THINKING_BUDGET)) ? Number(process.env.GEMINI_THINKING_BUDGET) : 16;
  const maxOut = Number.isFinite(Number(process.env.GEMINI_MAX_OUTPUT_TOKENS)) ? Number(process.env.GEMINI_MAX_OUTPUT_TOKENS) : 160;

  const geminiStart = Date.now();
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

  const r = await fetch(endpoint, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });

  const data = await r.json().catch(() => null);
  const geminiMs = Date.now() - geminiStart;

  let parsed = null;

  if (r.ok && data) {
    const text = extractGeminiText(data);
    let obj = safeParseJson(text);
    if (typeof obj === "string") obj = safeParseJson(obj);
    if (obj && isValidYunaResponse(obj)) parsed = normalize(obj);
  }

  if (!parsed) {
    parsed = { text: fallbackText(userMessage), action: "OnlyTalk", emotion: "Neutral", speed: 1.0 };
  }

  // ---- Store assistant message (sync) ----
  await putMessage({
    conversationId,
    role: "assistant",
    content: parsed.text,
    createdAtStr: nowMsStr(),
  });

  const totalMs = Date.now() - chatStart;

  res.setHeader("X-Chat-Ms", String(totalMs));
  res.setHeader("X-Gemini-Ms", String(geminiMs));
  res.setHeader("X-History-Limit", String(HISTORY_LIMIT));
  res.setHeader("X-Memory-Limit", String(MEMORY_LIMIT));
  res.setHeader("X-Thinking-Budget", String(thinkingBudget));

  return res.status(200).json({
    ...parsed,
    conversationId,
    assistantName,
  });
});

app.listen(PORT, "0.0.0.0", () => {
  console.log(`Yuna API listening on port ${PORT}`);
});

// ---------------- Helpers (same logic as worker) ----------------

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
    const k = String(r.key || r.mem_key || "").trim();
    const v = String(r.value || "").trim();
    if (!k || !v) continue;

    if (k === "likes" && v.length > 140) lines.push(`- ${k}: ${v.slice(0, 140)}…`);
    else lines.push(`- ${k}: ${v}`);

    if (lines.length >= 10) break;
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
  if (firstBrace !== -1 && lastBrace !== -1 && lastBrace > firstBrace) s = s.slice(firstBrace, lastBrace + 1);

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

// ---------- ElevenLabs helper ----------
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

// ---------- Memory extraction (same) ----------
function extractMemoryFromTextLocal(text) {
  const out = { name: "", likesAdd: "" };
  if (typeof text !== "string") return out;
  const s = text.trim();
  if (!s) return out;

  const nameMatch =
    s.match(/\bmy name is\s+([A-Za-z][A-Za-z'\- ]{0,30})\b/i) ||
    s.match(/\bcall me\s+([A-Za-z][A-Za-z'\- ]{0,30})\b/i) ||
    s.match(/\bi am\s+([A-Za-z][A-Za-z'\- ]{0,30})\b/i) ||
    s.match(/\bi'm\s+([A-Za-z][A-Za-z'\- ]{0,30})\b/i);

  if (nameMatch && nameMatch[1]) {
    const name = nameMatch[1].trim().split(/\s+/).slice(0, 3).join(" ");
    if (name && name.length <= 32) out.name = name;
  }

  const likeMatch =
    s.match(/\bi like\s+(.{1,60})$/i) ||
    s.match(/\bi love\s+(.{1,60})$/i) ||
    s.match(/\bmy favorite\s+([a-z ]{2,20})\s+is\s+(.{1,40})\b/i);

  if (likeMatch) {
    let value = "";
    if (likeMatch.length >= 3 && likeMatch[2]) value = `${likeMatch[1].trim()}: ${likeMatch[2].trim()}`;
    else if (likeMatch[1]) value = likeMatch[1].trim();

    value = value.replace(/[.?!]+$/, "").trim();
    if (value) out.likesAdd = value;
  }

  return out;
}

function mergeMemoryRows(dbRows, extracted) {
  // dbRows from Dynamo: { mem_key, value, confidence, updated_at }
  const rows = Array.isArray(dbRows) ? dbRows.map((r) => ({
    key: r.key ?? r.mem_key,
    value: r.value,
    confidence: r.confidence,
    updated_at: r.updated_at,
  })) : [];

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
    const existing = rows.find((r) => String(r.key) === "likes");
    const prev = existing?.value ? String(existing.value) : "";
    const merged = mergeUniqueList(prev, extracted.likesAdd);
    setRow("likes", merged.slice(0, 200), 0.75);
  }

  return rows;
}

async function persistExtractedMemoryDDB(userId, extracted, displayName, updatedAt) {
  try {
    if (extracted?.name) {
      await upsertMemory({
        userId,
        memKey: "name",
        value: extracted.name,
        confidence: 0.95,
        updatedAt,
      });
    }

    if (extracted?.likesAdd) {
      const existing = await getMemoryItem(userId, "likes");
      const prev = existing?.value ? String(existing.value) : "";
      const merged = mergeUniqueList(prev, extracted.likesAdd);
      await upsertMemory({
        userId,
        memKey: "likes",
        value: merged.slice(0, 200),
        confidence: 0.75,
        updatedAt,
      });
    }

    if (typeof displayName === "string") {
      const v = displayName.trim();
      if (v) {
        await upsertMemory({
          userId,
          memKey: "display_name",
          value: v.slice(0, 80),
          confidence: 0.9,
          updatedAt,
        });
      }
    }
  } catch {
    // ignore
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

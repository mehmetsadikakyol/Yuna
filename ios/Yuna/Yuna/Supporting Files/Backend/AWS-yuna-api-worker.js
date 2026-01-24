import express from "express";
import crypto from "crypto";

import {
  DynamoDBClient,
} from "@aws-sdk/client-dynamodb";

import {
  DynamoDBDocumentClient,
  PutCommand,
  UpdateCommand,
  DeleteCommand,
  QueryCommand,
  GetCommand,
  BatchWriteCommand,
} from "@aws-sdk/lib-dynamodb";

const app = express();
app.use(express.json({ limit: "1mb" }));

// ---------- ENV ----------
const PORT = Number(process.env.PORT || 3000);

const APP_AUTH_TOKEN = process.env.APP_AUTH_TOKEN || "";
const GEMINI_API_KEY = process.env.GEMINI_API_KEY || "";
const GEMINI_MODEL = process.env.GEMINI_MODEL || "gemini-2.5-flash";

const ELEVENLABS_API_KEY = process.env.ELEVENLABS_API_KEY || "";
const ELEVENLABS_VOICE_ID = process.env.ELEVENLABS_VOICE_ID || "";
const ELEVENLABS_MODEL_ID = process.env.ELEVENLABS_MODEL_ID || "eleven_multilingual_v2";
const ELEVEN_SIMILARITY_BOOST = process.env.ELEVEN_SIMILARITY_BOOST
  ? Number(process.env.ELEVEN_SIMILARITY_BOOST)
  : 0.85;

const DEFAULT_ASSISTANT_NAME = process.env.DEFAULT_ASSISTANT_NAME || "Yuna";

const HISTORY_LIMIT = Number.isFinite(Number(process.env.HISTORY_LIMIT)) ? Number(process.env.HISTORY_LIMIT) : 12;
const MEMORY_LIMIT = Number.isFinite(Number(process.env.MEMORY_LIMIT)) ? Number(process.env.MEMORY_LIMIT) : 80;
const GEMINI_THINKING_BUDGET = Number.isFinite(Number(process.env.GEMINI_THINKING_BUDGET))
  ? Number(process.env.GEMINI_THINKING_BUDGET)
  : 16;
const GEMINI_MAX_OUTPUT_TOKENS = Number.isFinite(Number(process.env.GEMINI_MAX_OUTPUT_TOKENS))
  ? Number(process.env.GEMINI_MAX_OUTPUT_TOKENS)
  : 160;

// DynamoDB table names
const T_USERS = process.env.T_USERS || "yuna_users";
const T_CONV = process.env.T_CONV || "yuna_conversations";
const T_MSG = process.env.T_MSG || "yuna_messages";
const T_MEM = process.env.T_MEM || "yuna_user_memory";

// ---------- DynamoDB client ----------
const ddb = DynamoDBDocumentClient.from(
  new DynamoDBClient({ region: process.env.AWS_REGION || "us-east-1" }),
  { marshallOptions: { removeUndefinedValues: true } }
);

// ---------- CORS ----------
function corsHeaders(req) {
  const origin = req.headers.origin || "*";
  return {
    "Access-Control-Allow-Origin": origin,
    "Access-Control-Allow-Methods": "POST, OPTIONS, GET",
    "Access-Control-Allow-Headers": "Content-Type, Authorization",
    "Access-Control-Max-Age": "86400",
  };
}

app.use((req, res, next) => {
  const h = corsHeaders(req);
  Object.entries(h).forEach(([k, v]) => res.setHeader(k, v));
  if (req.method === "OPTIONS") return res.status(204).send();
  next();
});

// ---------- Simple Bearer auth ----------
function requireAuth(req, res, next) {
  const auth = req.headers.authorization || "";
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }
  next();
}

// ---------- Rate limit (in-memory, per task) ----------
const ipHits = new Map();
function getClientIp(req) {
  return (
    req.headers["x-forwarded-for"]?.split(",")[0]?.trim() ||
    req.headers["x-real-ip"] ||
    req.socket?.remoteAddress ||
    "unknown"
  );
}
function isRateLimitedSafe(req) {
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
    if (ipHits.size > 5000) ipHits.clear();
    return entry.count > 40; // biraz daha esnek tuttum
  } catch {
    return false;
  }
}

// ---------- Health ----------
app.get("/health", (req, res) => res.status(200).send("ok"));

// =========================
// POST /user/forget
// =========================
app.post("/user/forget", requireAuth, async (req, res) => {
  const input = req.body || {};
  const userId = typeof input.userId === "string" ? input.userId.trim() : "";
  if (!userId) return res.status(400).json({ error: "Missing userId" });

  const now = Date.now();

  // 1) user_memory: delete by partition key (need query then batch delete)
  const mem = await ddb.send(
    new QueryCommand({
      TableName: T_MEM,
      KeyConditionExpression: "user_id = :u",
      ExpressionAttributeValues: { ":u": userId },
      Limit: 1000,
    })
  );

  if (mem.Items?.length) {
    const delReqs = mem.Items.map((it) => ({
      DeleteRequest: { Key: { user_id: userId, key: it.key } },
    }));
    await ddb.send(new BatchWriteCommand({ RequestItems: { [T_MEM]: delReqs } }));
  }

  // 2) conversations: list by GSI user_id then delete conv + messages
  const convs = await ddb.send(
    new QueryCommand({
      TableName: T_CONV,
      IndexName: "GSI1", // user_id + last_active_at
      KeyConditionExpression: "user_id = :u",
      ExpressionAttributeValues: { ":u": userId },
      Limit: 200,
    })
  );

  const convIds = (convs.Items || []).map((c) => c.conversation_id).filter(Boolean);

  for (const cid of convIds) {
    // delete messages (query by conversation_id then batch delete)
    const msgs = await ddb.send(
      new QueryCommand({
        TableName: T_MSG,
        KeyConditionExpression: "conversation_id = :c",
        ExpressionAttributeValues: { ":c": cid },
        Limit: 1000,
      })
    );
    if (msgs.Items?.length) {
      const delMsgs = msgs.Items.map((m) => ({
        DeleteRequest: { Key: { conversation_id: cid, created_at: m.created_at } },
      }));
      await ddb.send(new BatchWriteCommand({ RequestItems: { [T_MSG]: delMsgs } }));
    }

    // delete conversation item
    await ddb.send(
      new DeleteCommand({
        TableName: T_CONV,
        Key: { conversation_id: cid },
      })
    );
  }

  // user recordünü silmeyi istersen ekleriz (şimdilik tutuyorum)
  return res.json({ ok: true, userId, ts: now });
});

// =========================
// POST /tts (ElevenLabs stream)
// =========================
app.post("/tts", requireAuth, async (req, res) => {
  const input = req.body || {};
  if (!input || typeof input.text !== "string" || input.text.trim().length === 0) {
    return res.status(400).json({
      error: "Bad request. Expected JSON: { text: string, emotion?: string, speed?: number }",
    });
  }
  if (!ELEVENLABS_API_KEY) return res.status(500).json({ error: "Missing ELEVENLABS_API_KEY" });

  const voiceId = (input.voiceId && String(input.voiceId).trim()) || ELEVENLABS_VOICE_ID;
  const modelId = (input.modelId && String(input.modelId).trim()) || ELEVENLABS_MODEL_ID;
  if (!voiceId) return res.status(500).json({ error: "Missing ELEVENLABS_VOICE_ID (or pass voiceId)" });

  const text = input.text.trim();
  const emotion = typeof input.emotion === "string" ? input.emotion : "Neutral";
  const speed = Number.isFinite(Number(input.speed)) ? Number(input.speed) : 1.0;

  const stability = emotionToStability(emotion);
  const similarityBoost =
    Number.isFinite(Number(input.similarityBoost)) ? Number(input.similarityBoost) : ELEVEN_SIMILARITY_BOOST;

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
      "xi-api-key": ELEVENLABS_API_KEY,
      "Content-Type": "application/json",
      Accept: "audio/mpeg",
    },
    body: JSON.stringify(body),
  });

  if (!r.ok) {
    const errText = await r.text().catch(() => "");
    console.warn(`⚠️ ElevenLabs HTTP ${r.status}: ${errText.slice(0, 300)}`);
    return res.status(502).json({ error: "ElevenLabs error", status: r.status, details: errText || "(no body)" });
  }

  res.setHeader("Content-Type", "audio/mpeg");
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Yuna-Emotion", String(emotion));
  res.setHeader("X-Yuna-Speed", String(speed));

  // stream through
  const reader = r.body?.getReader();
  if (!reader) return res.status(502).json({ error: "Upstream did not return a stream" });

  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      res.write(Buffer.from(value));
    }
    res.end();
  } catch (e) {
    console.warn("TTS stream error:", e?.message || String(e));
    res.end();
  }
});

// =========================
// POST /chat (Gemini + DynamoDB)
// =========================
app.post("/chat", requireAuth, async (req, res) => {
  if (isRateLimitedSafe(req)) {
    return res.status(429).send("Too Many Requests");
  }

  const chatStart = Date.now();
  const input = req.body || {};

  if (!input || typeof input.message !== "string" || input.message.trim().length === 0) {
    return res.status(400).json({ error: "Bad request. Expected JSON: { userId, message, conversationId?, ... }" });
  }

  const userId = typeof input.userId === "string" ? input.userId.trim() : "";
  if (!userId) return res.status(400).json({ error: "Missing userId. Send { userId: string } with every /chat request." });

  let conversationId = typeof input.conversationId === "string" ? input.conversationId.trim() : "";
  if (!conversationId) conversationId = crypto.randomUUID();

  const persona = sanitizePersona(input.persona || {});
  const assistantName = persona.assistantName || DEFAULT_ASSISTANT_NAME;

  const userMessage = input.message.trim();
  const now = Date.now();

  // ---- upsert user (sync) ----
  await ddb.send(
    new PutCommand({
      TableName: T_USERS,
      Item: {
        user_id: userId,
        created_at: now, // ilk kezse
        last_seen_at: now,
        display_name: typeof input.displayName === "string" ? input.displayName.trim() : undefined,
        locale: typeof input.locale === "string" ? input.locale.trim() : undefined,
        timezone: typeof input.timezone === "string" ? input.timezone.trim() : undefined,
      },
      // overwrite is fine for now; istersen conditional ile “created_at only once” yaparız
    })
  ).catch(async () => {
    // fallback: update
    await ddb.send(
      new UpdateCommand({
        TableName: T_USERS,
        Key: { user_id: userId },
        UpdateExpression:
          "SET last_seen_at=:ls, display_name=if_not_exists(display_name,:dn), locale=if_not_exists(locale,:loc), timezone=if_not_exists(timezone,:tz)",
        ExpressionAttributeValues: {
          ":ls": now,
          ":dn": typeof input.displayName === "string" ? input.displayName.trim() : null,
          ":loc": typeof input.locale === "string" ? input.locale.trim() : null,
          ":tz": typeof input.timezone === "string" ? input.timezone.trim() : null,
        },
      })
    );
  });

  // ---- upsert conversation (sync) ----
  await ddb.send(
    new PutCommand({
      TableName: T_CONV,
      Item: {
        conversation_id: conversationId,
        user_id: userId,
        created_at: now,
        last_active_at: now,
        title: null,
      },
    })
  ).catch(async () => {
    await ddb.send(
      new UpdateCommand({
        TableName: T_CONV,
        Key: { conversation_id: conversationId },
        UpdateExpression: "SET last_active_at=:la",
        ExpressionAttributeValues: { ":la": now },
      })
    );
  });

  // ---- store user message (sync) ----
  await ddb.send(
    new PutCommand({
      TableName: T_MSG,
      Item: {
        conversation_id: conversationId,
        created_at: now,
        role: "user",
        content: userMessage,
      },
    })
  );

  // ---- local extract memory (immediate) ----
  const extracted = extractMemoryFromTextLocal(userMessage);

  // ---- defer memory persist (NON-BLOCKING) ----
  // ctx.waitUntil yok; burada “await etmiyoruz”.
  void persistExtractedMemory(ddb, userId, extracted, input?.displayName, now).catch((e) => {
    console.warn("[persistExtractedMemory] warning:", e?.message || String(e));
  });

  // ---- load memory + recent messages in parallel ----
  const memQuery = ddb.send(
    new QueryCommand({
      TableName: T_MEM,
      KeyConditionExpression: "user_id = :u",
      ExpressionAttributeValues: { ":u": userId },
      Limit: MEMORY_LIMIT,
    })
  );

  const historyQuery = ddb.send(
    new QueryCommand({
      TableName: T_MSG,
      KeyConditionExpression: "conversation_id = :c",
      ExpressionAttributeValues: { ":c": conversationId },
      ScanIndexForward: false, // newest first
      Limit: HISTORY_LIMIT,
    })
  );

  const [memRows, recent] = await Promise.all([memQuery, historyQuery]);

  const mergedMemRows = mergeMemoryRows(memRows.Items || [], extracted);
  const memoryBlock = buildMemoryBlock(mergedMemRows);

  const history = (recent.Items || [])
    .slice()
    .reverse()
    .map((r) => ({
      role: r.role === "assistant" ? "assistant" : "user",
      content: String(r.content || ""),
    }));

  // ---- Gemini ----
  if (!GEMINI_API_KEY) return res.status(500).json({ error: "Missing GEMINI_API_KEY" });

  const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(
    GEMINI_MODEL
  )}:generateContent?key=${encodeURIComponent(GEMINI_API_KEY)}`;

  const systemPrompt = buildSystemPrompt({
    assistantName,
    memoryBlock,
    personaStyle: persona.style,
  });

  const schema = buildYunaSchema();

  const geminiStart = Date.now();

  const payload = {
    system_instruction: { parts: [{ text: systemPrompt }] },
    contents: [...historyToGemini(history)],
    generationConfig: {
      responseMimeType: "application/json",
      responseSchema: schema,
      temperature: 0.55,
      topP: 0.9,
      maxOutputTokens: GEMINI_MAX_OUTPUT_TOKENS,
      thinkingConfig: { thinkingBudget: GEMINI_THINKING_BUDGET },
    },
  };

  const rr = await fetch(endpoint, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });

  const data = await rr.json().catch(() => null);
  const geminiMs = Date.now() - geminiStart;

  let parsed = null;
  if (rr.ok && data) {
    const text = extractGeminiText(data);
    let obj = safeParseJson(text);
    if (typeof obj === "string") obj = safeParseJson(obj);
    if (obj && isValidYunaResponse(obj)) parsed = normalize(obj);
  }
  if (!parsed) parsed = { text: fallbackText(userMessage), action: "OnlyTalk", emotion: "Neutral", speed: 1.0 };

  // ---- store assistant message (sync) ----
  await ddb.send(
    new PutCommand({
      TableName: T_MSG,
      Item: {
        conversation_id: conversationId,
        created_at: Date.now(),
        role: "assistant",
        content: parsed.text,
      },
    })
  );

  const totalMs = Date.now() - chatStart;

  res.setHeader("X-Chat-Ms", String(totalMs));
  res.setHeader("X-Gemini-Ms", String(geminiMs));
  res.setHeader("X-History-Limit", String(HISTORY_LIMIT));
  res.setHeader("X-Memory-Limit", String(MEMORY_LIMIT));
  res.setHeader("X-Thinking-Budget", String(GEMINI_THINKING_BUDGET));

  return res.json({
    ...parsed,
    conversationId,
    assistantName,
  });
});

// ---------- Helpers (Worker’dakiyle aynı mantık) ----------
function sanitizePersona(p) {
  const out = {};
  if (p && typeof p === "object") {
    if (typeof p.assistantName === "string") {
      const name = p.assistantName.trim().slice(0, 24);
      out.assistantName = name.replace(/[^\p{L}\p{N}\s._-]/gu, "");
    }
    if (typeof p.style === "string") out.style = p.style.trim().slice(0, 120);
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
      emotion: { type: "STRING", enum: ["Neutral","Happy","Joy","Excited","Calm","Sad","Angry","Confused","Surprised","Flirty","Cute","Pouty"] },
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
    if (k === "likes" && v.length > 140) lines.push(`- ${k}: ${v.slice(0, 140)}…`);
    else lines.push(`- ${k}: ${v}`);
    if (lines.length >= 10) break;
  }
  return lines.join("\n");
}

function historyToGemini(history) {
  const slice = Array.isArray(history) ? history.slice(-HISTORY_LIMIT) : [];
  return slice
    .filter((m) => m && (m.role === "user" || m.role === "assistant") && typeof m.content === "string")
    .map((m) => ({ role: m.role === "assistant" ? "model" : "user", parts: [{ text: m.content }] }));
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
  return { text: String(obj.text).trim(), action: obj.action, emotion: obj.emotion, speed: Math.round(speed * 1000) / 1000 };
}
function clamp(n, a, b) { return Math.max(a, Math.min(b, n)); }
function fallbackText(userMessage) { return userMessage ? "I’m here with you. Tell me more." : "I’m here with you."; }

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
    default: return 0.50;
  }
}

// ---- Memory extraction (same) ----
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

  if (nameMatch?.[1]) {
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

function mergeUniqueList(prev, next) {
  const items = new Set(String(prev || "").split(" | ").map((x) => x.trim()).filter(Boolean));
  const n = String(next || "").trim();
  if (n) items.add(n);
  return Array.from(items).slice(-6).join(" | ");
}

function mergeMemoryRows(dbRows, extracted) {
  const rows = Array.isArray(dbRows) ? dbRows.slice() : [];
  function setRow(key, value, confidence) {
    if (!key || !value) return;
    const idx = rows.findIndex((r) => String(r.key) === key);
    if (idx >= 0) rows[idx] = { ...rows[idx], key, value, confidence: Math.max(Number(rows[idx].confidence || 0), confidence) };
    else rows.unshift({ user_id: extracted.user_id, key, value, confidence });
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

async function upsertMemory(userId, key, value, confidence, now) {
  await ddb.send(
    new PutCommand({
      TableName: T_MEM,
      Item: { user_id: userId, key, value, confidence, updated_at: now },
    })
  );
}

async function persistExtractedMemory(ddbClient, userId, extracted, displayName, now) {
  // name
  if (extracted?.name) await upsertMemory(userId, "name", extracted.name, 0.95, now);

  // likes: read current then merge (to avoid overwrite)
  if (extracted?.likesAdd) {
    const existing = await ddbClient.send(
      new GetCommand({ TableName: T_MEM, Key: { user_id: userId, key: "likes" } })
    );
    const prev = existing?.Item?.value ? String(existing.Item.value) : "";
    const merged = mergeUniqueList(prev, extracted.likesAdd);
    await upsertMemory(userId, "likes", merged.slice(0, 200), 0.75, now);
  }

  if (typeof displayName === "string") {
    const v = displayName.trim();
    if (v) await upsertMemory(userId, "display_name", v.slice(0, 80), 0.9, now);
  }
}

// ---------- start ----------
app.listen(PORT, "0.0.0.0", () => {
  console.log(`Yuna API listening on port ${PORT}`);
});

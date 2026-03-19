// server.js (ECS/Fargate + ALB + DynamoDB) — DB WRITE'lı minimal sürüm
// - /health -> "ok"
// - /diag   -> env + DynamoDB DescribeTable
// - /chat   -> Bearer auth + DynamoDB write (users + conversations + messages + (optional) memory)
// NOT: crypto/randomUUID KULLANMIYOR. conversationId yoksa timestamp tabanlı üretir.

import { GoogleAuth } from "google-auth-library";

import { Readable } from "node:stream";
import express from "express";
import {
  DynamoDBClient,
  DescribeTableCommand,
} from "@aws-sdk/client-dynamodb";
import {
  DynamoDBDocumentClient,
  PutCommand,
  UpdateCommand,
  QueryCommand,
  DeleteCommand,
  GetCommand,
} from "@aws-sdk/lib-dynamodb";

import * as jose from "jose";
import * as crypto from "crypto";

const GCP_PROJECT = process.env.GOOGLE_CLOUD_PROJECT || "";
const GCP_LOCATION = process.env.GOOGLE_CLOUD_LOCATION || "us-central1";
const VERTEX_MODEL = process.env.VERTEX_GEMINI_MODEL || "gemini-2.5-flash";

const app = express();
app.use(express.json({ limit: "10mb" }));

const PORT = Number(process.env.PORT || 3000);
const REGION = process.env.AWS_REGION || process.env.AWS_DEFAULT_REGION || "us-east-1";

// ---- Env (table names) ----
const T_USERS = process.env.DDB_TABLE_USERS || "yuna_users";
const T_CONV  = process.env.DDB_TABLE_CONVERSATIONS || "yuna_conversations";
const T_MSG   = process.env.DDB_TABLE_MESSAGES || "yuna_messages";
const T_MEM   = process.env.DDB_TABLE_USER_MEMORY || "yuna_user_memory";

// ---- Extra tables (memorywrite) ----
const T_MEM_EVENTS = process.env.DDB_TABLE_MEMORY_EVENTS || "yuna_memory_events"; // PK user_id, SK event_id
const T_RATE = process.env.DDB_TABLE_RATE_LIMITS || "yuna_memory_rate";          // PK user_id, SK bucket (Number)

const T_USAGE = process.env.DDB_TABLE_USAGE_DAILY || "yuna_usage_daily";

const T_SUBS = process.env.DDB_TABLE_SUBSCRIPTIONS || "yuna_subscriptions";
const T_IAP_EVENTS = process.env.DDB_TABLE_IAP_EVENTS || "yuna_iap_events";

const IAP_ALLOWED_BUNDLES = (process.env.IAP_ALLOWED_BUNDLES || "com.coreapps.yuna")
  .split(",")
  .map(s => s.trim())
  .filter(Boolean);

// ---- Memorywrite rate limit ----
const MEMWRITE_PER_MIN = Number.isFinite(Number(process.env.MEMWRITE_PER_MIN)) ? Number(process.env.MEMWRITE_PER_MIN) : 20;

// ---- Limits ----
const HISTORY_LIMIT = Number.isFinite(Number(process.env.HISTORY_LIMIT)) ? Number(process.env.HISTORY_LIMIT) : 12;
const MEMORY_LIMIT  = Number.isFinite(Number(process.env.MEMORY_LIMIT)) ? Number(process.env.MEMORY_LIMIT) : 80;

// ---- YouTube env ----
const YOUTUBE_API_KEY = process.env.YOUTUBE_API_KEY || "";
const YOUTUBE_MAX_RESULTS = 5;

// ---- Gemini env ----
const GEMINI_API_KEY = process.env.GEMINI_API_KEY || "";
const GEMINI_MODEL = process.env.GEMINI_MODEL || "gemini-2.5-flash";
const GEMINI_THINKING_BUDGET = Number.isFinite(Number(process.env.GEMINI_THINKING_BUDGET))
  ? Number(process.env.GEMINI_THINKING_BUDGET)
  : 32;
const GEMINI_PHOTO_THINKING_BUDGET = Number.isFinite(Number(process.env.GEMINI_PHOTO_THINKING_BUDGET))
  ? Number(process.env.GEMINI_PHOTO_THINKING_BUDGET)
  : 200;
const GEMINI_MAX_OUTPUT_TOKENS = Number.isFinite(Number(process.env.GEMINI_MAX_OUTPUT_TOKENS))
  ? Number(process.env.GEMINI_MAX_OUTPUT_TOKENS)
  : 240;

// ---- ElevenLabs env (şimdilik endpoint yok, sadece env hazır) ----
const ELEVENLABS_API_KEY = process.env.ELEVENLABS_API_KEY || "";
const ELEVENLABS_MODEL_ID = process.env.ELEVENLABS_MODEL_ID || "eleven_multilingual_v2";

// ---- Cartesia env ----
const CARTESIA_API_KEY = process.env.CARTESIA_API_KEY || "";
const CARTESIA_MODEL_ID = process.env.CARTESIA_MODEL_ID || "sonic-3";
const CARTESIA_VOICE_ID = process.env.CARTESIA_VOICE_ID || "";
const CARTESIA_VERSION  = "2024-06-10";

// ---- Inworld env ----
const INWORLD_API_KEY  = process.env.INWORLD_API_KEY  || ""; // Inworld Studio'dan alınan Base64 credential
const INWORLD_MODEL_ID = process.env.INWORLD_MODEL_ID || "inworld-tts-1.5-max";
const INWORLD_VOICE_ID = process.env.INWORLD_VOICE_ID || "";

// ---- Auth ----
const APP_AUTH_TOKEN = process.env.APP_AUTH_TOKEN || "";



// ---- Dynamo clients ----
const ddb = new DynamoDBClient({ region: REGION });
const doc = DynamoDBDocumentClient.from(ddb, {
  marshallOptions: { removeUndefinedValues: true },
});

const MEMORY_KEYS = [
  "name",
  "display_name",
  "likes",
  "dislikes",
  "hobby",
  "bio",
  "projects",
  "goals",
  "routines",
  "favorites",
  "communication_style",
];

const MERGE_KEYS = new Set(["likes","dislikes","hobby","projects","favorites"]);

const MEMORY_KEY_SET = new Set(MEMORY_KEYS);

let authClient = null;

function loadGcpCredentialsFromEnvSafe() {
  const raw = process.env.GCP_SA_JSON || "";
  if (!raw) return null;
  try { return JSON.parse(raw); } catch { return null; }
}

function getAuthClient() {
  if (authClient) return authClient;

  const creds = loadGcpCredentialsFromEnvSafe();
  if (!creds) throw new Error("Missing or invalid GCP_SA_JSON");

  authClient = new GoogleAuth({
    credentials: creds,
    scopes: ["https://www.googleapis.com/auth/cloud-platform"],
  });

  return authClient;
}

async function getAccessToken() {
  const client = await getAuthClient().getClient();
  const tokenResponse = await client.getAccessToken();
  const token = tokenResponse?.token || tokenResponse;
  if (!token) throw new Error("Missing GCP access token");
  return token;
}

function readUserIdAsIs(input) {
  return (input && typeof input.userId === "string") ? input.userId : "";
}
// --------------------
// Health
// --------------------
app.get("/health", (_req, res) => res.status(200).send("ok"));

// --------------------
// Diag: env + DescribeTable
// --------------------
app.get("/diag", async (_req, res) => {
  try {
    const out = {
      ok: true,
      ts: Date.now(),
      port: PORT,
      env: {
        APP_AUTH_TOKEN: mask(APP_AUTH_TOKEN),
        AWS_REGION: REGION,
        DDB_TABLE_USERS: T_USERS,
        DDB_TABLE_CONVERSATIONS: T_CONV,
        DDB_TABLE_MESSAGES: T_MSG,
        DDB_TABLE_USER_MEMORY: T_MEM,
        GEMINI_API_KEY: mask(GEMINI_API_KEY),
        ELEVENLABS_API_KEY: mask(ELEVENLABS_API_KEY),
      },
      ddb: {},
    };

    const r = await ddb.send(new DescribeTableCommand({ TableName: T_USERS }));
    out.ddb = { ok: true, tableStatus: r?.Table?.TableStatus || "UNKNOWN" };
    return res.json(out);
  } catch (e) {
    return res.status(500).json({ ok: false, error: errText(e) });
  }
});


// --------------------
// Credits (daily remaining)
// GET /credits?userId=...
// SOURCE OF TRUTH: yuna_subscriptions
// IMPORTANT: do NOT trust `status`; only trust expires_at_ms
// --------------------

app.get("/credits", async (req, res) => {
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const userId = (typeof req.query.userId === "string") ? req.query.userId : "";
  if (!userId) return res.status(400).json({ error: "Missing userId" });

  const now = Date.now();
  const day = dayKeyUTC(now);

  // ✅ SOURCE OF TRUTH: recompute
  // setUserPlanByRecomputing zaten subs tablosunu okuyup users.plan yazıyor
  let plan = "free";
  let planDebug = null;

  try {
    plan = await setUserPlanByRecomputing(userId, now);

    // (isteğe bağlı) debug: subs’taki en büyük expires vs now farkı
    // log yazamadığımız için response içine koyuyoruz.
    const r = await doc.send(
      new QueryCommand({
        TableName: T_SUBS,
        KeyConditionExpression: "user_id = :u",
        ExpressionAttributeValues: { ":u": userId },
        ConsistentRead: true,
      })
    );
    const items = Array.isArray(r?.Items) ? r.Items : [];
    const maxExp = items.reduce((m, it) => Math.max(m, Number(it?.expires_at_ms || 0)), 0);

    planDebug = {
      nowMs: now,
      maxExpiresAtMs: maxExp,
      diffMs: maxExp - now,
      subsCount: items.length,
    };
  } catch (e) {
    plan = "free";
    planDebug = { nowMs: now, error: errText(e) };
  }

  const { voiceLimit, textLimit } = planLimits(plan);

  // 2) Read usage row
  let voiceUsed = 0;
  let textUsed = 0;
  let updatedAt = 0;
  let ttl = 0;

  try {
    const r = await doc.send(
      new GetCommand({
        TableName: T_USAGE,
        Key: { user_id: userId, day },
      })
    );

    const it = r?.Item || {};
    voiceUsed = Number(it.voice_used || 0);
    textUsed = Number(it.text_used || 0);
    updatedAt = Number(it.updated_at || 0);
    ttl = Number(it.ttl || 0);
  } catch (e) {
    return res.status(500).json({ error: "Usage read failed", details: errText(e) });
  }

  return res.json({
    ok: true,
    userId,
    day,

    // ✅ client artık sadece bunu kullanacak
    plan,                 // "free" | "plus" | "pro" | "ultra"
    planSource: "server_recompute",

    voiceUsed,
    textUsed,
    voiceLimit,
    textLimit,
    voiceRemaining: Math.max(0, voiceLimit - voiceUsed),
    textRemaining: Math.max(0, textLimit - textUsed),

    updatedAt,
    ttl,

    // ✅ tüm planların limitleri — client hard-code etmek zorunda kalmasın
    planLimits: {
      free:  planLimits("free"),
      plus:  planLimits("plus"),
      pro:   planLimits("pro"),
      ultra: planLimits("ultra"),
    },

    // ✅ teşhis için (istersen kaldırırız)
    planDebug,
  });
});


// =====================
// IAP CLAIM (client -> server)
// =====================
app.post("/iap/claim", async (req, res) => {
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = req.body || {};
  const providedUserId = readUserIdAsIs(input);
  const signedTransactionInfo =
    typeof input.signedTransactionInfo === "string" ? input.signedTransactionInfo.trim() : "";

  if (!signedTransactionInfo) {
    return res.status(400).json({ error: "Missing signedTransactionInfo" });
  }

  // 1) Verify + decode tx JWS
  let tx;
  try {
    tx = await verifyAndDecodeStoreKitJws(signedTransactionInfo);
  } catch (e) {
    return res.status(400).json({ error: "Invalid signedTransactionInfo", details: errText(e) });
  }

  // 2) bundle allowlist check (critical)
  const bundleId = String(tx?.bundleId || tx?.bundle_id || "").trim();
  if (!bundleId || !IAP_ALLOWED_BUNDLES.includes(bundleId)) {
    return res.status(400).json({ error: "INVALID_BUNDLE_ID", bundleId });
  }

    const userId = providedUserId;
    if (!userId) {
      return res.status(400).json({ error: "Missing userId" });
    }

  // 4) Required fields
  const productId = String(tx?.productId || tx?.product_id || "").trim();
  const originalTxId = String(tx?.originalTransactionId || tx?.original_transaction_id || "").trim();
  const expiresAtMs = normalizeEpochMs(tx?.expiresDate || tx?.expires_date || 0);
  const environment = String(tx?.environment || "").trim();

  if (!productId || !originalTxId || !expiresAtMs) {
    return res.status(400).json({ error: "Transaction payload missing fields" });
  }

  // 5) Idempotency (namespace: claim_)
  const claimEventId = `claim_${originalTxId}_${hashShort(signedTransactionInfo)}`;
  let first = false;
  try {
    first = await claimIapEventOnce(claimEventId);
  } catch (e) {
    return res.status(500).json({ error: "Idempotency failed", details: errText(e) });
  }

  const active = isSubscriptionActiveFromTxPayload(tx);
  const status = active ? "active" : "expired";
    
  

  // 6) Upsert only on first-time claim (duplicate ise DB'yi tekrar yazmaya gerek yok)
  if (first) {
      
      const currentPlan = await setUserPlanByRecomputing(userId);
      const requestedPlan = planFromProductId(productId);
      
      let bigger = isPlanBiggerThan(requestedPlan, currentPlan);
      
      if (bigger)
      {
          try {
              await upsertSubscriptionAndUserPlan({
                  userId,
                  originalTxId,
                  productId,
                  expiresAtMs,
                  environment,
                  status,
              });
          } catch (e) {
              return res.status(500).json({ error: "Subscription upsert failed", details: errText(e) });
          }
      }
  }

  // ✅ 7) SOURCE OF TRUTH: recompute sonucu (veya users.plan)
  // upsertSubscriptionAndUserPlan zaten recompute çağırıyor; duplicate case'te de recompute yapalım ki
  // client her zaman doğru planı cache'leyebilsin.
  let finalPlan = "free";
  try {
    finalPlan = await setUserPlanByRecomputing(userId); // "free" | "plus" | "pro"
  } catch {
    finalPlan = "free";
  }

  return res.json({
    ok: true,
    userId,
    plan: finalPlan,              // ✅ EN ÖNEMLİ: recompute plan
    productId,
    originalTransactionId: originalTxId,
    expiresAtMs,
    active,                       // debug için kalsın
    duplicate: !first,
  });
});
// =====================
// IAP NOTIFICATIONS (Apple -> server)
// =====================
app.post("/iap/notifications", async (req, res) => {


  const signedPayload =
    typeof req.body?.signedPayload === "string" ? req.body.signedPayload.trim() : "";
  if (!signedPayload) return res.status(400).json({ error: "Missing signedPayload" });

  // 1) Verify notification JWS
  let notif;
  try {
    notif = await verifyAndDecodeStoreKitJws(signedPayload);
  } catch (e) {
    return res.status(400).json({ error: "Invalid signedPayload", details: errText(e) });
  }

  // 2) Idempotency (namespace: notif_)
  const notificationUUID = String(notif?.notificationUUID || "").trim();
  const eventId = notificationUUID
    ? `notif_${notificationUUID}`
    : `notif_h_${hashShort(signedPayload)}`;

  try {
    const first = await claimIapEventOnce(eventId);
    if (!first) return res.status(200).json({ ok: true, duplicate: true });
  } catch (e) {
    return res.status(500).json({ error: "Idempotency failed", details: errText(e) });
  }

  // 3) signedTransactionInfo and verify
  const signedTx = String(notif?.data?.signedTransactionInfo || "").trim();
  if (!signedTx) return res.status(200).json({ ok: true, note: "No signedTransactionInfo" });

  let tx;
  try {
    tx = await verifyAndDecodeStoreKitJws(signedTx);
  } catch (e) {
    return res.status(400).json({ error: "Invalid signedTransactionInfo", details: errText(e) });
  }

  // 4) bundle allowlist check (critical)
  const bundleId = String(tx?.bundleId || tx?.bundle_id || "").trim();
  if (!bundleId || !IAP_ALLOWED_BUNDLES.includes(bundleId)) {
    return res.status(400).json({ error: "INVALID_BUNDLE_ID", bundleId });
  }

  // 5) Parse fields (support snake_case too)
  const productId = String(tx?.productId || tx?.product_id || "").trim();
  const originalTxId = String(tx?.originalTransactionId || tx?.original_transaction_id || "").trim();
  const expiresAtMs = normalizeEpochMs(tx?.expiresDate || tx?.expires_date || 0);
  const environment = String(tx?.environment || "").trim();

  if (!originalTxId) return res.status(200).json({ ok: true, note: "Missing originalTransactionId" });

  // ✅ Guard: don't update plan with incomplete tx
  if (!productId || !expiresAtMs) {
    return res.status(200).json({ ok: true, note: "Missing productId/expiresAtMs" });
  }

  // 6) Resolve userId:
  // - Prefer existing mapping from subscriptions table (GSI lookup)
  // - Fallback to appAccountToken if mapping doesn't exist (e.g. /claim never happened)
  let userId = "";
  try {
    const r = await doc.send(
      new QueryCommand({
        TableName: T_SUBS,
        IndexName: "gsi_original_tx",
        KeyConditionExpression: "original_tx_id = :o",
        ExpressionAttributeValues: { ":o": originalTxId },
        Limit: 1,
        ScanIndexForward: false,
      })
    );
      userId = String(r?.Items?.[0]?.user_id || "");
  } catch (e) {
    console.warn("[iap] gsi lookup failed:", errText(e));
  }

  if (!userId) {
      console.warn("[iap] no user mapping. originalTxId:", originalTxId);
      return res.status(200).json({ ok: true, note: "No user mapping yet" });
  }

  const active = isSubscriptionActiveFromTxPayload(tx);
  const status = active ? "active" : "expired";

  try {
    await upsertSubscriptionAndUserPlan({
      userId,
      originalTxId,
      productId,
      expiresAtMs,
      environment,
      status,
    });
  } catch (e) {
    return res.status(500).json({ error: "Subscription update failed", details: errText(e) });
  }

  return res.status(200).json({ ok: true });
});

// --------------------
// Chat (Gemini + DDB write)
// --------------------
app.post("/chat", async (req, res) => {
  const startAll = Date.now();

  // ---- CORS (opsiyonel) ----
  // (ALB arkasında genelde gerekmez; app client için bırakıyoruz)
  // res.setHeader("Access-Control-Allow-Origin", req.headers.origin || "*");

  // ---- Bearer auth ----
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = req.body || {};
  const userId = readUserIdAsIs(input);
  const message = typeof input.message === "string" ? input.message.trim() : "";

  if (!userId) return res.status(400).json({ error: "Missing userId" });
  if (!message) return res.status(400).json({ error: "Missing message" });
    
    const creditMode =
      input.creditMode === "text" || input.creditMode === "voice"
        ? input.creditMode
        : "voice"; // default: voice
    
    
    
    const now = Date.now();
    const day = dayKeyUTC(now);

    const plan = await getUserPlan(userId);

    let usage = null;

    // ✅ SADECE text chat ise text kredisi düş
    if (creditMode === "text") {
      try {
        usage = await chargeUsageDaily({
          userId,
          plan,
          day,
          addVoice: 0,
          addText: 1
        });
      } catch (e) {
        return res.status(500).json({
          error: "Usage charge failed",
          details: errText(e)
        });
      }

      if (!usage.ok) {
        return res.status(429).json({
          error: "TEXT_LIMIT_REACHED",
          plan,
          day
        });
      }
    }
    else {
      const g = await doc.send(new GetCommand({
        TableName: T_USAGE,
        Key: { user_id: userId, day },
        ConsistentRead: true,
      }));

      const attrs = g?.Item || {};
      const voiceUsed = Number(attrs.voice_used || 0);

      const { voiceLimit } = planLimits(plan);

      const voiceRemaining = voiceLimit - voiceUsed;

      if (voiceRemaining <= 0) {
        return res.status(429).json({
          error: "VOICE_LIMIT_REACHED",
          plan,
          day
        });
      }
    }
    

  let conversationId = typeof input.conversationId === "string" ? input.conversationId.trim() : "";
  if (!conversationId) conversationId = makeConversationId(userId);


  // 1) USERS upsert (write)
  // users: PK user_id
  const userItem = {
    user_id: userId,
    created_at: now,
    last_seen_at: now,
    display_name: typeof input.displayName === "string" ? input.displayName.trim().slice(0, 80) : undefined,
    timezone: typeof input.timezone === "string" ? input.timezone.trim().slice(0, 32) : undefined
  };

  try {
    // Put overwrite OK (idempotent-ish). created_at her seferinde değişmesin istiyorsan Update ile condition yapılır.
      await doc.send(new UpdateCommand({
        TableName: T_USERS,
        Key: { user_id: userId },
        UpdateExpression: `
          SET last_seen_at = :now,
              display_name = :dn,
              #tz = :tz,
              created_at = if_not_exists(created_at, :now)
        `,
        ExpressionAttributeNames: {
          "#tz": "timezone",
        },
        ExpressionAttributeValues: {
          ":now": now,
          ":dn": userItem.display_name ?? null,
          ":tz": userItem.timezone ?? null,
        }
      }));
  } catch (e) {
    return res.status(500).json({ error: "DDB users write failed", details: errText(e) });
  }

  // 2) CONVERSATIONS upsert (write)
  // conversations: PK user_id, SK conversation_id
    // 2) CONVERSATIONS upsert (write) — don't overwrite created_at
    try {
      await doc.send(
        new UpdateCommand({
          TableName: T_CONV,
          Key: { user_id: userId, conversation_id: conversationId },
          UpdateExpression: `
            SET last_active_at = :now,
                created_at = if_not_exists(created_at, :now),
                title = if_not_exists(title, :title)
          `,
          ExpressionAttributeValues: {
            ":now": now,
            ":title": null, // title hiç set edilmediyse null kalsın (istersen kaldırırız)
          },
        })
      );
    } catch (e) {
      return res.status(500).json({ error: "DDB conversations write failed", details: errText(e) });
    }

    // 3) MESSAGES write (user) — unique created_at
    const userMsgTs = uniqMs(now);

    try {
      await doc.send(
        new PutCommand({
          TableName: T_MSG,
          Item: {
            conversation_id: conversationId,
            created_at: userMsgTs,
            role: "user",
            content: message,
          },
        })
      );
    } catch (e) {
      return res.status(500).json({ error: "DDB messages write failed (user)", details: errText(e) });
    }

  
  // 5) Load memory + history (parallel)
  let memoryRows = [];
  let historyRows = [];
  try {
      const memP = doc.send(new QueryCommand({
        TableName: T_MEM,
        IndexName: "gsi_user_updated",
        KeyConditionExpression: "user_id = :u",
        ExpressionAttributeValues: { ":u": userId },
        Limit: MEMORY_LIMIT,
        ScanIndexForward: false, // updated_at desc
      }));

    // messages: last N by created_at desc
    const histP = doc.send(
      new QueryCommand({
        TableName: T_MSG,
        KeyConditionExpression: "conversation_id = :c",
        ExpressionAttributeValues: { ":c": conversationId },
        Limit: HISTORY_LIMIT,
        ScanIndexForward: false,
      })
    );

    const [memRes, histRes] = await Promise.all([memP, histP]);
    memoryRows = Array.isArray(memRes?.Items) ? memRes.Items : [];
    historyRows = Array.isArray(histRes?.Items) ? histRes.Items : [];
  } catch (e) {
    console.warn("[read] memory/history read failed:", errText(e));
  }

  const memoryBlock = buildMemoryBlockFromDdb(memoryRows);
  const history = historyRows
    .slice()
    .reverse()
    .map((r) => ({
      role: r.role === "assistant" ? "assistant" : "user",
      content: String(r.content || ""),
    }));

  // 6) Gemini call
  if (!GEMINI_API_KEY) {
    return res.status(500).json({ error: "Missing GEMINI_API_KEY" });
  }

  const assistantName = (input?.persona?.assistantName && String(input.persona.assistantName).trim().slice(0, 24)) || "Yuna";
    
    // ✅ NEW: iOS'tan gelen gender (avatar bazlı)
  const assistantGenderRaw =
     (input?.persona?.assistantGender && String(input.persona.assistantGender).trim().toLowerCase()) || "female";

  // Allowlist (backend dil bilmeden sadece whitelist)
  const assistantGender = ["female", "male", "neutral", "nonbinary"].includes(assistantGenderRaw)
      ? assistantGenderRaw
      : "female";
    
    
  const personaStyle = (input?.persona?.style && String(input.persona.style).trim().slice(0, 120)) || "";
  const personaCfg = normalizePersonaConfig(input?.persona);
    
  const systemPrompt = buildSystemPrompt({ assistantName, assistantGender, memoryBlock, personaStyle, personaCfg });
  const schema = buildYunaSchema();

  const geminiStart = Date.now();
  let parsed = null;

  try {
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

    const endpoint =
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(GEMINI_MODEL)}:generateContent` +
      `?key=${encodeURIComponent(GEMINI_API_KEY)}`;

    const r = await fetch(endpoint, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });

    const data = await r.json().catch(() => null);
    const text = extractGeminiText(data);
    let obj = safeParseJson(text);
    if (typeof obj === "string") obj = safeParseJson(obj);
    if (obj && isValidYunaResponse(obj)) parsed = normalize(obj);

    if (!parsed) {
        parsed = fallbackResponse(FALLBACK.CHAT_GENERIC);
    }
  } catch (e) {
      console.warn("[gemini] error:", errText(e));
      parsed = fallbackResponse(FALLBACK.CHAT_GENERIC);
  }

  const geminiMs = Date.now() - geminiStart;

  // 7) Store assistant message (write)
    try {
      const storedText =
        (typeof parsed?.text === "string" && parsed.text.trim().length > 0)
          ? parsed.text
          : (parsed?.fallbackCode ? `[${String(parsed.fallbackCode).trim()}]` : "[FALLBACK]");

        const assistantMsgTs = uniqMs(Date.now());
        
      await doc.send(
        new PutCommand({
          TableName: T_MSG,
          Item: {
            conversation_id: conversationId,
            created_at: assistantMsgTs,
            role: "assistant",
            content: storedText,
          },
        })
      );
    } catch (e) {
      console.warn("[messages] assistant write failed:", errText(e));
    }

  const totalMs = Date.now() - startAll;

  // Headers (diag)
  res.setHeader("X-Chat-Ms", String(totalMs));
  res.setHeader("X-Gemini-Ms", String(geminiMs));
  res.setHeader("X-History-Limit", String(HISTORY_LIMIT));
  res.setHeader("X-Memory-Limit", String(MEMORY_LIMIT));
  res.setHeader("X-Thinking-Budget", String(GEMINI_THINKING_BUDGET));

    return res.json({
      ...parsed,
      conversationId,
      assistantName
    });
});



// Forget (DELETE chat + memory only) — SAFE RESET
// Deletes (best-effort):
//   - messages (all conversations)
//   - conversations
//   - memory rows
//   - memory idempotency events
//   - (optional) rate limit counters
// Does NOT delete:
//   - usage daily rows
//   - subscriptions rows / plan
//   - users row

app.post("/user/forget", async (req, res) => {
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = req.body || {};
  const userId = readUserIdAsIs(input);
  if (!userId) return res.status(400).json({ error: "Missing userId" });

  const startedAt = Date.now();

  const counters = {
    conversations_seen: 0,
    messages_seen: 0,

    msg_deleted: 0,
    conv_deleted: 0,

    mem_deleted: 0,
    mem_events_deleted: 0,
    rate_deleted: 0,

  };

  // -------- Query+Delete helper (page-by-page, no accumulation) --------
  async function queryAndDeleteAll({ queryParams, keyOf, onPage }) {
    let lastKey = undefined;
    let seen = 0;
    let deleted = 0;

    do {
      const r = await doc.send(
        new QueryCommand({
          ...queryParams,
          ExclusiveStartKey: lastKey,
        })
      );

      const items = Array.isArray(r?.Items) ? r.Items : [];
      seen += items.length;

      if (typeof onPage === "function") {
        await onPage(items);
      } else {
        for (const it of items) {
          const key = keyOf(it);
          if (!key) continue;

          await doc.send(
            new DeleteCommand({
              TableName: queryParams.TableName,
              Key: key,
            })
          );
          deleted++;
        }
      }

      lastKey = r?.LastEvaluatedKey;
    } while (lastKey);

    return { seen, deleted };
  }

  try {
    // 1) Conversations -> for each conversation delete ALL messages -> delete conversation row
    let convLastKey = undefined;

    do {
      const convRes = await doc.send(
        new QueryCommand({
          TableName: T_CONV,
          KeyConditionExpression: "user_id = :u",
          ExpressionAttributeValues: { ":u": userId },
          ExclusiveStartKey: convLastKey,
        })
      );

      const convItems = Array.isArray(convRes?.Items) ? convRes.Items : [];
      counters.conversations_seen += convItems.length;

      for (const c of convItems) {
        const cid = String(c?.conversation_id || "").trim();
        if (!cid) continue;

        // 1a) Delete messages for this conversation (pagination safe)
        const rMsg = await queryAndDeleteAll({
          queryParams: {
            TableName: T_MSG,
            KeyConditionExpression: "conversation_id = :c",
            ExpressionAttributeValues: { ":c": cid },
          },
          keyOf: (m) => {
            if (m?.created_at == null) return null;
            return { conversation_id: cid, created_at: Number(m.created_at) };
          },
        });

        counters.messages_seen += rMsg.seen;
        counters.msg_deleted += rMsg.deleted;

        // 1b) Delete conversation row itself
        await doc.send(
          new DeleteCommand({
            TableName: T_CONV,
            Key: { user_id: userId, conversation_id: cid },
          })
        );
        counters.conv_deleted++;
      }

      convLastKey = convRes?.LastEvaluatedKey;
    } while (convLastKey);

    // 2) Delete memory rows (T_MEM: PK user_id, SK mem_key)
    {
      const rMem = await queryAndDeleteAll({
        queryParams: {
          TableName: T_MEM,
          KeyConditionExpression: "user_id = :u",
          ExpressionAttributeValues: { ":u": userId },
        },
        keyOf: (it) => {
          const k = String(it?.mem_key || "").trim();
          if (!k) return null;
          return { user_id: userId, mem_key: k };
        },
      });
      counters.mem_deleted += rMem.deleted;
    }

    // 3) Delete memory idempotency events (T_MEM_EVENTS: PK user_id, SK event_id)
    {
      const rEv = await queryAndDeleteAll({
        queryParams: {
          TableName: T_MEM_EVENTS,
          KeyConditionExpression: "user_id = :u",
          ExpressionAttributeValues: { ":u": userId },
        },
        keyOf: (it) => {
          const eid = String(it?.event_id || "").trim();
          if (!eid) return null;
          return { user_id: userId, event_id: eid };
        },
      });
      counters.mem_events_deleted += rEv.deleted;
    }

    // 4) Delete rate limit counters (T_RATE: PK user_id, SK bucket(Number))
    {
      const rRate = await queryAndDeleteAll({
        queryParams: {
          TableName: T_RATE,
          KeyConditionExpression: "user_id = :u",
          ExpressionAttributeValues: { ":u": userId },
        },
        keyOf: (it) => {
          if (it?.bucket == null) return null;
          return { user_id: userId, bucket: Number(it.bucket) };
        },
      });
      counters.rate_deleted += rRate.deleted;
    }



    return res.json({
      ok: true,
      userId,
      ts: Date.now(),
      ms: Date.now() - startedAt,
      counters,
    });
  } catch (e) {
    return res.status(500).json({ ok: false, error: errText(e) });
  }
});


// --------------------
// TTS (Gemini 2.5 TTS) — PCM(base64) -> WAV
// --------------------
app.post("/tts_gemini", async (req, res) => {
  // ---- Bearer auth ----
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = req.body || {};
  if (!input || typeof input.text !== "string" || input.text.trim().length === 0) {
    return res.status(400).json({
      error:
        "Bad request. Expected JSON: { text: string, emotion?: string, speed?: number, voiceId?: string, modelId?: string }",
    });
  }

  if (!process.env.GEMINI_API_KEY) {
    return res.status(500).json({ error: "Missing GEMINI_API_KEY env var" });
  }

  const text = input.text.trim();
  const emotion = typeof input.emotion === "string" ? input.emotion : "Neutral";
  const speed = Number.isFinite(Number(input.speed)) ? Number(input.speed) : 1.0;

  // Gemini TTS model
  const model =
    (input.modelId && String(input.modelId).trim()) ||
    process.env.GEMINI_TTS_MODEL ||
    "gemini-2.5-flash-preview-tts";

  // Gemini voiceName (prebuilt voice)
  const voiceName =
    (input.voiceId && String(input.voiceId).trim()) ||
    process.env.GEMINI_TTS_VOICE ||
    "Kore";

  // Style control Gemini’de prompt ile olur (parametre yok).
  // Basit ve etkili: "Say cheerfully: …" gibi.
  const stylePrefix = emotionToGeminiStylePrefix(emotion);
  const prompt = `${stylePrefix}${text}`;

  const endpoint =
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent` +
    `?key=${encodeURIComponent(process.env.GEMINI_API_KEY)}`;

  let r, data;
  try {
    r = await fetch(endpoint, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        contents: [{ parts: [{ text: prompt }] }],
        generationConfig: {
          responseModalities: ["AUDIO"],
          speechConfig: {
            voiceConfig: {
              prebuiltVoiceConfig: { voiceName },
            },
          },
        },
        model,
      }),
    });

    data = await r.json().catch(() => null);
  } catch (e) {
    return res.status(502).json({ error: "Gemini fetch failed", details: errText(e) });
  }

  if (!r || !r.ok) {
    const details = data ? JSON.stringify(data).slice(0, 1200) : "(no body)";
    console.warn(`⚠️ Gemini TTS HTTP ${r ? r.status : "NO_RESP"}: ${details}`);
    return res.status(502).json({
      error: "Gemini TTS error",
      status: r ? r.status : 0,
      details,
    });
  }

  const b64 = data?.candidates?.[0]?.content?.parts?.[0]?.inlineData?.data;
  if (!b64 || typeof b64 !== "string") {
    return res.status(502).json({
      error: "Gemini TTS returned no audio data",
      details: JSON.stringify(data || {}).slice(0, 1200),
    });
  }

  // PCM (s16le) bytes
  const pcm = Buffer.from(b64, "base64");

  // Doc örneği 24kHz / 16-bit / mono kabulüyle WAV paketle
  const sampleRate = 24000;
  const channels = 1;
  const bitsPerSample = 16;

  const wav = pcmToWav(pcm, sampleRate, channels, bitsPerSample);

  // ---- Response headers ----
  res.status(200);
  res.setHeader("Content-Type", "audio/wav");
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Yuna-Emotion", String(emotion));
  res.setHeader("X-Yuna-Speed", String(speed));
  res.setHeader("X-Yuna-Voice", String(voiceName));
  res.setHeader("X-Yuna-Model", String(model));

  // Unity DownloadHandlerAudioClip WAV’ı tek seferde alacak; chunked olsa bile clip’i sona kadar bekler.
  return res.end(wav);
});


// --------------------
// TTS (OpenAI) — STREAM THROUGH (no buffering)
// --------------------
app.post("/tts-openai", async (req, res) => {
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = req.body || {};
  if (!input || typeof input.text !== "string" || input.text.trim().length === 0) {
    return res.status(400).json({
      error: "Bad request. Expected JSON: { text: string, emotion?: string, speed?: number, voiceId?: string, modelId?: string }",
    });
  }

  if (!process.env.OPENAI_API_KEY) {
    return res.status(500).json({ error: "Missing OPENAI_API_KEY env var" });
  }

  const text = input.text.trim();
  const emotion = typeof input.emotion === "string" ? input.emotion : "Neutral";

  // ✅ OpenAI'nin native speed paramı var (0.25..4.0). Unity'deki pitch'e mecbur değilsin.
  const speed = Number.isFinite(Number(input.speed)) ? Number(input.speed) : 1.0;
  const clampedSpeed = Math.max(0.25, Math.min(4.0, speed));

  // voiceId'yi OpenAI voice olarak kullanıyoruz (Unity drop-in kalsın)
  const voice =
    (input.voiceId && String(input.voiceId).trim()) ||
    process.env.OPENAI_TTS_VOICE ||
    "coral"; // ✅ daha "kadın" hissiyatlı başlangıç önerisi (aşağıda açıklıyorum)

  const model =
    (input.modelId && String(input.modelId).trim()) ||
    process.env.OPENAI_TTS_MODEL ||
    "gpt-4o-mini-tts";

  // ✅ En iyi pratik: metne ekleme yapma, instructions kullan
  const instructionByEmotion = {
    Neutral: "Speak naturally, clear and friendly.",
    Happy: "Speak in a cheerful, upbeat tone with a warm smile.",
    Joy: "Sound joyful and excited, but still natural.",
    Excited: "Speak with energetic enthusiasm and quicker cadence.",
    Calm: "Speak calmly and softly, with relaxed pacing.",
    Sad: "Speak gently with a slightly somber tone, not dramatic.",
    Angry: "Speak firmly and assertively, controlled—no shouting.",
    Confused: "Speak with mild uncertainty and curious intonation.",
    Surprised: "Sound pleasantly surprised with rising intonation.",
    Flirty: "Speak playfully and lightly, subtle and charming.",
    Cute: "Speak sweetly with a slightly playful tone.",
    Pouty: "Speak with a mild pout, slightly reluctant but cute.",
  };

  const instructions =
    instructionByEmotion[emotion] || instructionByEmotion.Neutral;

  const endpoint = "https://api.openai.com/v1/audio/speech";

  let upstream;
  try {
    upstream = await fetch(endpoint, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${process.env.OPENAI_API_KEY}`,
        "Content-Type": "application/json",
        Accept: "audio/mpeg",
      },
      body: JSON.stringify({
        model,
        voice,
        input: text,
        instructions,          // ✅ doğru yer
        response_format: "mp3",
       // speed: clampedSpeed,   // ✅ native speed
        // stream_format: "audio" // default zaten audio; SSE istemiyorsan gerek yok
      }),
    });
  } catch (e) {
    return res.status(502).json({ error: "OpenAI fetch failed", details: errText(e) });
  }

  if (!upstream.ok) {
    let errBody = "";
    try { errBody = await upstream.text(); } catch {}
    return res.status(502).json({
      error: "OpenAI TTS error",
      status: upstream.status,
      details: errBody || "(no body)",
    });
  }

  res.status(200);
  res.setHeader("Content-Type", "audio/mpeg");
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Yuna-Emotion", String(emotion));
  res.setHeader("X-Yuna-Speed", String(clampedSpeed));
  res.setHeader("X-Yuna-Voice", String(voice));
  res.setHeader("X-Yuna-Model", String(model));
  res.setHeader("X-Accel-Buffering", "no");

  try {
    const nodeStream = Readable.fromWeb(upstream.body);
    nodeStream.on("error", () => { try { res.end(); } catch {} });
    nodeStream.pipe(res);
  } catch (e) {
    return res.status(500).json({ error: "TTS stream setup failed", details: errText(e) });
  }
});

// --------------------
// TTS (ElevenLabs) — STREAM THROUGH (no buffering)
// --------------------
async function ttsElevenLabsHandler(req, res, bodyOverrides = {}) {
  // ---- Bearer auth ----
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = { ...(req.body || {}), ...bodyOverrides };
  if (!input || typeof input.text !== "string" || input.text.trim().length === 0) {
    return res.status(400).json({
      error: "Bad request. Expected JSON: { text: string, emotion?: string, speed?: number, voiceId?: string, modelId?: string, similarityBoost?: number }",
    });
  }

  if (!ELEVENLABS_API_KEY) {
    return res.status(500).json({ error: "Missing ELEVENLABS_API_KEY env var" });
  }
    
  const userId = readUserIdAsIs(input);
  if (!userId) return res.status(400).json({ error: "Missing userId" });

  const voiceId = input.voiceId;
  const modelId =
    (input.modelId && String(input.modelId).trim()) ||
    ELEVENLABS_MODEL_ID ||
    "eleven_multilingual_v2";

  if (!voiceId) {
    return res.status(500).json({ error: "Missing ELEVENLABS_VOICE_ID" });
  }

  const text = input.text.trim();
  const emotion = typeof input.emotion === "string" ? input.emotion : "Neutral";
  const speed = Number.isFinite(Number(input.speed)) ? Number(input.speed) : 1.0;
    
    const now = Date.now();
    const day = dayKeyUTC(now);
    const plan = await getUserPlan(userId);

    const chars = text.length; // system credit = character count

    let usage;
    try {
      usage = await chargeUsageDaily({
        userId,
        plan,
        day,
        addVoice: chars,
        addText: 0
      });
    } catch (e) {
      return res.status(500).json({ error: "Usage charge failed", details: errText(e) });
    }

    if (!usage.ok) {
      return res.status(402).json({
        error: "VOICE_LIMIT_REACHED",
        plan,
        day
      });
    }
    
    

  const stability = emotionToStability(emotion);

  const similarityBoost = Number.isFinite(Number(input.similarityBoost))
    ? Number(input.similarityBoost)
    : (Number.isFinite(Number(process.env.ELEVEN_SIMILARITY_BOOST))
        ? Number(process.env.ELEVEN_SIMILARITY_BOOST)
        : 0.85);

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

  let upstream;
  try {
    upstream = await fetch(endpoint, {
      method: "POST",
      headers: {
        "xi-api-key": ELEVENLABS_API_KEY,
        "Content-Type": "application/json",
        "Accept": "audio/mpeg",
      },
      body: JSON.stringify(body),
    });
  } catch (e) {
    return res.status(502).json({ error: "ElevenLabs fetch failed", details: errText(e) });
  }

  if (!upstream.ok) {
    let errBody = "";
    try { errBody = await upstream.text(); } catch {}
    console.warn(`⚠️ ElevenLabs HTTP ${upstream.status}: ${String(errBody).slice(0, 300)}`);
    return res.status(502).json({
      error: "ElevenLabs error",
      status: upstream.status,
      details: errBody || "(no body)",
    });
  }

  // ---- Response headers ----
  res.status(200);
  res.setHeader("Content-Type", "audio/mpeg");
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Yuna-Emotion", String(emotion));
  res.setHeader("X-Yuna-Speed", String(speed));

  // CORS (opsiyonel, istersen aç)
  // res.setHeader("Access-Control-Allow-Origin", req.headers.origin || "*");
  // res.setHeader("Access-Control-Allow-Headers", "Content-Type, Authorization");
  // res.setHeader("Access-Control-Allow-Methods", "POST, OPTIONS");

  // ---- STREAM THROUGH ----
  try {
    // Node fetch returns a web ReadableStream -> convert to Node stream
    const nodeStream = Readable.fromWeb(upstream.body);
    nodeStream.on("error", (e) => {
      console.warn("[tts] stream error:", errText(e));
      try { res.end(); } catch {}
    });
    nodeStream.pipe(res);
  } catch (e) {
    return res.status(500).json({ error: "TTS stream setup failed", details: errText(e) });
  }
}
app.post("/tts-elevenlabs", (req, res) => ttsElevenLabsHandler(req, res));

// --------------------
// TTS (Cartesia) — chunk + concat + stream (MP3)
// Body: { text, userId, voiceId?, modelId?, emotion?, speed?, language? }
// --------------------
async function ttsCartesiaHandler(req, res, bodyOverrides = {}) {
  // ---- Bearer auth ----
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = { ...(req.body || {}), ...bodyOverrides };
  if (!input || typeof input.text !== "string" || input.text.trim().length === 0) {
    return res.status(400).json({ error: "Bad request. Expected JSON: { text: string, userId: string, voiceId?: string }" });
  }

  if (!CARTESIA_API_KEY) {
    return res.status(500).json({ error: "Missing CARTESIA_API_KEY env var" });
  }

  const userId = readUserIdAsIs(input);
  if (!userId) return res.status(400).json({ error: "Missing userId" });

  const text     = input.text.trim();
  const emotion  = typeof input.emotion === "string" ? input.emotion : "Neutral";
  const speed    = Number.isFinite(Number(input.speed)) ? Number(input.speed) : 1.0;
  const voiceId  = (input.voiceId && String(input.voiceId).trim()) || CARTESIA_VOICE_ID;
  const modelId  = (input.modelId && String(input.modelId).trim()) || CARTESIA_MODEL_ID;
  const language = (input.language && String(input.language).trim()) || "en";

  if (!voiceId) {
    return res.status(500).json({ error: "Missing voiceId (set CARTESIA_VOICE_ID env or pass voiceId in body)" });
  }

  // ---- Credit charge ----
  const now  = Date.now();
  const day  = dayKeyUTC(now);
  const plan = await getUserPlan(userId);
  const chars = text.length;

  let usage;
  try {
    usage = await chargeUsageDaily({ userId, plan, day, addVoice: chars, addText: 0 });
  } catch (e) {
    return res.status(500).json({ error: "Usage charge failed", details: errText(e) });
  }
  if (!usage.ok) {
    return res.status(402).json({ error: "VOICE_LIMIT_REACHED", plan, day });
  }

  // ---- Cartesia'nın 500 karakter limitine göre chunk'la ----
  const chunks     = chunkText(text);
  const emotionStr = emotionToCartesia(emotion);

  const cartesiaSpeed = Math.min(1.5, Math.max(0.6, speed));

  const generationConfig = { speed: cartesiaSpeed };
  if (emotionStr) generationConfig.emotion = emotionStr;

  // ---- Her chunk için Cartesia'ya istek at, MP3 buffer'larını birleştir ----
  const buffers = [];
  for (const chunk of chunks) {
    const body = {
      model_id:   modelId,
      transcript: chunk,
      voice:      { mode: "id", id: voiceId },
      output_format: {
        container:   "mp3",
        sample_rate: 44100,
        bit_rate:    128000,
      },
      language,
      ...(Object.keys(generationConfig).length > 0 ? { generation_config: generationConfig } : {}),
    };

    let upstream;
    try {
      upstream = await fetch("https://api.cartesia.ai/tts/bytes", {
        method: "POST",
        headers: {
          "Authorization":   `Bearer ${CARTESIA_API_KEY}`,
          "Cartesia-Version": CARTESIA_VERSION,
          "Content-Type":    "application/json",
        },
        body: JSON.stringify(body),
      });
    } catch (e) {
      return res.status(502).json({ error: "Cartesia fetch failed", details: errText(e) });
    }

    if (!upstream.ok) {
      let errBody = "";
      try { errBody = await upstream.text(); } catch {}
      console.warn(`⚠️ Cartesia HTTP ${upstream.status}: ${String(errBody).slice(0, 300)}`);
      return res.status(502).json({ error: "Cartesia error", status: upstream.status, details: errBody || "(no body)" });
    }

    const buf = Buffer.from(await upstream.arrayBuffer());
    buffers.push(buf);
  }

  const audio = Buffer.concat(buffers);

  res.status(200);
  res.setHeader("Content-Type", "audio/mpeg");
  res.setHeader("Content-Length", String(audio.length));
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Yuna-Emotion", String(emotion));
  res.setHeader("X-Yuna-Speed", String(speed));
  res.end(audio);
}
app.post("/tts-cartesia", (req, res) => ttsCartesiaHandler(req, res));

// --------------------
// TTS (Inworld) — Base64 response (MP3)
// Body: { text, userId, voiceId?, modelId?, emotion?, speed? }
// Dil metinden otomatik algılanır, ayrıca language parametresi gerekmez.
// --------------------
async function ttsInworldHandler(req, res, bodyOverrides = {}) {
  // ---- Bearer auth ----
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = { ...(req.body || {}), ...bodyOverrides };
  if (!input || typeof input.text !== "string" || input.text.trim().length === 0) {
    return res.status(400).json({ error: "Bad request. Expected JSON: { text: string, userId: string, voiceId?: string }" });
  }

  if (!INWORLD_API_KEY) {
    return res.status(500).json({ error: "Missing INWORLD_API_KEY env var" });
  }

  const userId = readUserIdAsIs(input);
  if (!userId) return res.status(400).json({ error: "Missing userId" });

  const text    = input.text.trim();
  const emotion = typeof input.emotion === "string" ? input.emotion : "Neutral";
  const speed   = Number.isFinite(Number(input.speed)) ? Number(input.speed) : 1.0;
  const voiceId = (input.voiceId && String(input.voiceId).trim()) || INWORLD_VOICE_ID;
  const modelId = (input.modelId && String(input.modelId).trim()) || INWORLD_MODEL_ID;

  if (!voiceId) {
    return res.status(500).json({ error: "Missing voiceId (set INWORLD_VOICE_ID env or pass voiceId in body)" });
  }

  // ---- Credit charge ----
  const now   = Date.now();
  const day   = dayKeyUTC(now);
  const plan  = await getUserPlan(userId);
  const chars = text.length;

  let usage;
  try {
    usage = await chargeUsageDaily({ userId, plan, day, addVoice: chars, addText: 0 });
  } catch (e) {
    return res.status(500).json({ error: "Usage charge failed", details: errText(e) });
  }
  if (!usage.ok) {
    return res.status(402).json({ error: "VOICE_LIMIT_REACHED", plan, day });
  }

  const speakingRate = Math.min(1.5, Math.max(0.5, speed));
  const temperature  = emotionToInworld(emotion);

  const body = {
    text,
    voiceId,
    modelId,
    audioConfig: {
      audioEncoding:  "MP3",
      sampleRateHertz: 44100,
      speakingRate,
    },
    temperature,
  };

  let upstream;
  try {
    upstream = await fetch("https://api.inworld.ai/tts/v1/voice", {
      method: "POST",
      headers: {
        "Authorization": `Basic ${INWORLD_API_KEY}`,
        "Content-Type":  "application/json",
      },
      body: JSON.stringify(body),
    });
  } catch (e) {
    return res.status(502).json({ error: "Inworld fetch failed", details: errText(e) });
  }

  if (!upstream.ok) {
    let errBody = "";
    try { errBody = await upstream.text(); } catch {}
    console.warn(`⚠️ Inworld HTTP ${upstream.status}: ${String(errBody).slice(0, 300)}`);
    return res.status(502).json({ error: "Inworld error", status: upstream.status, details: errBody || "(no body)" });
  }

  const data = await upstream.json();
  const b64  = data?.audioContent;
  if (!b64 || typeof b64 !== "string") {
    return res.status(502).json({ error: "Inworld returned no audioContent", details: JSON.stringify(data || {}).slice(0, 500) });
  }

  const audio = Buffer.from(b64, "base64");
  res.status(200);
  res.setHeader("Content-Type",   "audio/mpeg");
  res.setHeader("Content-Length", String(audio.length));
  res.setHeader("Cache-Control",  "no-store");
  res.setHeader("X-Yuna-Emotion", String(emotion));
  res.setHeader("X-Yuna-Speed",   String(speed));
  res.end(audio);
}
app.post("/tts-inworld", (req, res) => ttsInworldHandler(req, res));

// --------------------
// TTS Router — client bu sabit endpoint'i çağırır
// Body: { text, userId, voiceIdElevenLabs, voiceIdCartesia, voiceIdInworld, emotion?, speed?, language? }
// TTS_PROVIDER env değişkeni ile yönlendirme yapılır ("elevenlabs" | "cartesia" | "inworld")
// --------------------
app.post("/tts", (req, res) => {
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const provider = (process.env.TTS_PROVIDER || "elevenlabs").toLowerCase().trim();
  const body     = req.body || {};

  if (provider === "inworld") {
    const voiceId = (body.voiceIdInworld && String(body.voiceIdInworld).trim()) || body.voiceId;
    return ttsInworldHandler(req, res, { voiceId });
  } else if (provider === "cartesia") {
    const voiceId = (body.voiceIdCartesia && String(body.voiceIdCartesia).trim()) || body.voiceId;
    return ttsCartesiaHandler(req, res, { voiceId });
  } else {
    const voiceId = (body.voiceIdElevenLabs && String(body.voiceIdElevenLabs).trim()) || body.voiceId;
    return ttsElevenLabsHandler(req, res, { voiceId });
  }
});

// --------------------
// Memorywrite (async, idempotent, rate-limited, eviction)
// - Accepts: { userId, message, eventId, conversationId?, createdAt?, displayName?, timezone? }
// - Returns quickly: 202 Accepted
// --------------------
app.post("/memorywrite", async (req, res) => {
  // ---- Bearer auth ----
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = req.body || {};
  const userId = readUserIdAsIs(input);
  const message = typeof input.message === "string" ? input.message.trim() : "";
  const eventId = typeof input.eventId === "string" ? input.eventId.trim() : "";
  const now = Date.now();

  if (!userId) return res.status(400).json({ error: "Missing userId" });
  if (!message) return res.status(400).json({ error: "Missing message" });
  if (!eventId) return res.status(400).json({ error: "Missing eventId" });

  // ✅ Respond immediately (client fire-and-forget) — processing continues
  res.status(202).json({ ok: true, accepted: true });

  // Continue async work (do not block response)
  setImmediate(async () => {
    try {
      // (2) Idempotency: only process once per (userId,eventId)
      const firstTime = await claimMemoryEventOnce(userId, eventId, now);
      if (!firstTime) return; // duplicate -> ignore

      // (4) Rate limit: increment per-minute counter (distributed-safe)
      const rl = await bumpRateCounter(userId, now);

      // If extreme abuse -> stop doing expensive extraction
      if (rl.count > MEMWRITE_PER_MIN * 3) {
        console.warn("[memorywrite] hard-throttle user:", userId, "count:", rl.count);
        return;
      }

      // (1) Extract memory from USER text using Gemini (no sensitive filtering)
      if (!GEMINI_API_KEY) {
        console.warn("[memorywrite] missing GEMINI_API_KEY");
        return;
      }

      const extracted = await geminiExtractMemory({
        userMessage: message,
        displayName: typeof input.displayName === "string" ? input.displayName.trim().slice(0, 80) : "",
        timezone: typeof input.timezone === "string" ? input.timezone.trim().slice(0, 64) : "",
      });

      // nothing to write
      if (!extracted || !Array.isArray(extracted.memories) || extracted.memories.length === 0) {
        // Still consider eviction if user is abusing and memory is bloated
        if (rl.count > MEMWRITE_PER_MIN * 1.1) {
          await evictIfOverLimit(userId);
        }
        return;
      }

      // Normalize + allowlist keys (no sensitive filter; but still guard keys)
        const items = extracted.memories
          .map((m) => ({
            key: String(m.key || "").trim(),
            value: String(m.value || "").trim(),
            confidence: Number(m.confidence),
          }))
          .filter((m) => MEMORY_KEY_SET.has(m.key) && m.value.length > 0 && Number.isFinite(m.confidence))
          .slice(0, 3);

        for (const m of items) {
          if (MERGE_KEYS.has(m.key)) {
            const merged = await mergeKeyList(userId, m.key, m.value); // ✅ FIX
            await upsertMemoryMaxConfidence(userId, m.key, merged.slice(0, 200), clamp(m.confidence, 0.1, 0.99), now);
          } else {
            await upsertMemoryMaxConfidence(userId, m.key, m.value.slice(0, 200), clamp(m.confidence, 0.1, 0.99), now);
          }
        }


      // (4) If user exceeds limit by 10%, evict 30% least important
      if (rl.count > MEMWRITE_PER_MIN * 1.1) {
        await evictIfOverLimit(userId);
      }
    } catch (e) {
      console.warn("[memorywrite] async error:", errText(e));
    }
  });
});

// --------------------
// Command
// --------------------

app.post("/commandVideo", async (req, res) => {
  // ---- Bearer auth ----
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = req.body || {};
  const userId = readUserIdAsIs(input);
  const message = typeof input.message === "string" ? input.message.trim() : "";
  const candidates = Array.isArray(input.candidates) ? input.candidates : [];

  if (!userId) return res.status(400).json({ error: "Missing userId" });
  if (!message) return res.status(400).json({ error: "Missing message" });

  // candidates yoksa açma kararı vermesin
  const safeCandidates = candidates.slice(0, 5).map((x) => ({
    title: String(x?.title || "").slice(0, 160),
    videoId: String(x?.videoId || "").slice(0, 32),
    url: String(x?.url || "").slice(0, 400),
  }));

  let command = "Nothing";
  try {
    command = await geminiClassifyVideoCommand({
      userMessage: message,
      candidates: safeCandidates,
    });
  } catch (e) {
    console.warn("[/commandVideo] classifier error:", errText(e));
    command = "Nothing";
  }

  // ✅ Strict response
  return res.json({ command });
});

// --------------------
// SearchVideo (YouTube ONLY)
// - Finds up to 3 videos using YouTube Data API v3
// - Returns: { message, links: [{title,url,videoId}], conversationId }
// --------------------
app.post("/searchVideo", async (req, res) => {
  const startAll = Date.now();
  // ... auth + input parsing

   // ---- Bearer auth ----
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  if (!YOUTUBE_API_KEY) {
    return res.status(500).json({ error: "Missing YOUTUBE_API_KEY env var" });
  }

  const input = req.body || {};
    const userId = readUserIdAsIs(input);
  const message = typeof input.message === "string" ? input.message.trim() : "";
  let conversationId = typeof input.conversationId === "string" ? input.conversationId.trim() : "";
    const region = String(
      input.region ||
      regionFromTimezone(input.timezone) ||
      ""
    ).trim().toUpperCase(); // yoksa bos olsun ignore edilsin

  if (!userId) return res.status(400).json({ error: "Missing userId" });
  if (!message) return res.status(400).json({ error: "Missing message" });
    
  // 1) conversationId oluştur
  if (!conversationId) conversationId = makeConversationId(userId);

  // 2) Query extract (Gemini)
  let extractedQuery = "";
  try {
    const out = await geminiExtractYouTubeQuery({ userMessage: message });
    extractedQuery = String(out?.query || "").trim();
  } catch (e) {
    console.warn("[/searchVideo] query extractor error:", errText(e));
    extractedQuery = ""; // fallback aşağıda
  }

  // 3) Fallback (bounded) — sadece length, dil fix yok
  const query = (extractedQuery || message).slice(0, 200);

  try {
    const max = YOUTUBE_MAX_RESULTS;
    const retrieved = await youtubeSearch({ query, maxResults: max , region });
    const picked = pickNewestN(retrieved, YOUTUBE_MAX_RESULTS);

      // ✅ Fetch durations via videos.list
      const ids = picked.map(v => String(v?.videoId || "").trim()).filter(Boolean);
      let durMap = new Map();
      try {
        durMap = await youtubeFetchDurations({ videoIds: ids });
      } catch (e) {
        console.warn("[/searchVideo] durations fetch failed:", errText(e));
        durMap = new Map();
      }

      // ✅ Attach duration fields
      const pickedWithDur = picked.map(v => {
        const vid = String(v?.videoId || "").trim();
        const d = durMap.get(vid);
        return {
          ...v,
          durationIso: d?.durationIso || "",
          durationSec: Number.isFinite(Number(d?.durationSec)) ? Number(d.durationSec) : 0,
        };
      });

      const header = await geminiBuildVideoHeader({ userMessage: message });
      const outMessage = buildVideoChoiceMessage({ header, videos: pickedWithDur });

      const headerOk = typeof header === "string" && header.trim().length > 0;

      return res.json({
        message: outMessage,
        links: pickedWithDur,
        conversationId,
        debugQuery: query,

        // ✅ if header translation came back empty, let client show localized "I found some videos…"
        fallbackCode: headerOk ? undefined : FALLBACK.SEARCH_VIDEO_HEADER_FALLBACK,
      });
      
  } catch (e) {
    return res.json({
      message: " ",
      links: [],
      conversationId,
      debugQuery: query + " | " + errText(e).slice(0, 160),

      fallbackCode: FALLBACK.SEARCH_VIDEO_FAILED,
    });
  }
});

// --------------------
// SearchInternet
//
// --------------------
app.post("/search", async (req, res) => {
  const startAll = Date.now();

  // ---- Bearer auth ----
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = req.body || {};
    const userId = readUserIdAsIs(input);
  const message = typeof input.message === "string" ? input.message.trim() : "";
  const timezone = typeof input.timezone === "string" ? input.timezone.trim().slice(0, 64) : "";
  let conversationId = typeof input.conversationId === "string" ? input.conversationId.trim() : "";
 
  if (!userId) return res.status(400).json({ error: "Missing userId" });
  if (!message) return res.status(400).json({ error: "Missing message" });

  if (!conversationId) conversationId = makeConversationId(userId);

  try {
    const out = await vertexGroundedAnswer({
      message,
      timezone
    });

    // (Optional) store assistant message to history (aynı kalsın)
      const assistantMsgTs = uniqMs(Date.now());
    try {
      await doc.send(
        new PutCommand({
          TableName: T_MSG,
          Item: {
            conversation_id: conversationId,
            created_at: assistantMsgTs,
            role: "assistant",
            content: out.text,
          },
        })
      );
    } catch (e) {
      console.warn("[/search] assistant write failed:", errText(e));
    }

    const totalMs = Date.now() - startAll;
    res.setHeader("X-Search-Ms", String(totalMs));

    return res.json({
      text: out.text,
      action: "OnlyTalk",
      emotion: "Neutral",
      speed: 1.0,
      conversationId,
      assistantName: "Yuna",
    });
  } catch (e) {
    console.warn("[/search] grounded error:", errText(e));
    const fb = fallbackResponse(FALLBACK.SEARCH_INTERNET_FAILED);
    return res.json({
      ...fb,
      conversationId,
      assistantName: "Yuna",
    });
  }
});
// --------------------
// POST /askPhoto
// Vision: Gemini multimodal image analysis
// --------------------
app.post("/askPhoto", async (req, res) => {
  const startAll = Date.now();

  // ---- Bearer auth ----
  const auth = String(req.headers.authorization || "");
  const expected = `Bearer ${APP_AUTH_TOKEN}`;
  if (!APP_AUTH_TOKEN || auth !== expected) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const input = req.body || {};
  const userId = readUserIdAsIs(input);
  const message = typeof input.message === "string" ? input.message.trim() : "";
  const imageBase64 = typeof input.imageBase64 === "string" ? input.imageBase64.trim() : "";
  const mimeTypeRaw = typeof input.mimeType === "string" ? input.mimeType.trim().toLowerCase() : "";
  const ALLOWED_MIME = ["image/jpeg", "image/png", "image/webp", "image/heic", "image/heif"];
  const mimeType = ALLOWED_MIME.includes(mimeTypeRaw) ? mimeTypeRaw : "image/jpeg";

  if (!userId) return res.status(400).json({ error: "Missing userId" });
  if (!imageBase64) return res.status(400).json({ error: "Missing imageBase64" });

  // ---- Credit check (mirrors /chat logic) ----
  const creditMode =
    input.creditMode === "text" || input.creditMode === "voice"
      ? input.creditMode
      : "voice"; // default: voice

  const now = Date.now();
  const day = dayKeyUTC(now);
  const plan = await getUserPlan(userId);

  if (creditMode === "text") {
    let usage = null;
    try {
      usage = await chargeUsageDaily({ userId, plan, day, addVoice: 0, addText: 1 });
    } catch (e) {
      return res.status(500).json({ error: "Usage charge failed", details: errText(e) });
    }
    if (!usage.ok) {
      return res.status(429).json({ error: "TEXT_LIMIT_REACHED", plan, day });
    }
  } else {
    // voice: only check limit, actual deduction happens in /tts-elevenlabs
    const g = await doc.send(new GetCommand({
      TableName: T_USAGE,
      Key: { user_id: userId, day },
      ConsistentRead: true,
    }));
    const attrs = g?.Item || {};
    const voiceUsed = Number(attrs.voice_used || 0);
    const { voiceLimit } = planLimits(plan);
    if (voiceLimit - voiceUsed <= 0) {
      return res.status(429).json({ error: "VOICE_LIMIT_REACHED", plan, day });
    }
  }

  // ---- Conversation ----
  let conversationId = typeof input.conversationId === "string" ? input.conversationId.trim() : "";
  if (!conversationId) conversationId = makeConversationId(userId);

  // ---- Save user message (text only, never base64) ----
  const userMsgText = message ? `[📷 Photo] ${message}` : "[📷 Photo]";
  const userMsgTs = uniqMs(now);
  try {
    await doc.send(new PutCommand({
      TableName: T_MSG,
      Item: {
        conversation_id: conversationId,
        created_at: userMsgTs,
        role: "user",
        content: userMsgText,
      },
    }));
  } catch (e) {
    console.warn("[/askPhoto] user message write failed:", errText(e));
  }

  // ---- Gemini multimodal call ----
  if (!GEMINI_API_KEY) {
    return res.status(500).json({ error: "Missing GEMINI_API_KEY" });
  }

  const assistantName =
    (input?.persona?.assistantName && String(input.persona.assistantName).trim().slice(0, 24)) || "Yuna";

  const langInstruction = message.trim()
    ? `Respond in the same language as this message: "${message.trim().slice(0, 120)}".`
    : "";

  const systemPrompt = [
    `You are ${assistantName}, a helpful and friendly AI assistant.`,
    "The user has shared an image and may have a question about it.",
    "Analyze the image carefully and provide a helpful, accurate response.",
    "Be concise.",
    langInstruction,
    "If no specific question is asked, describe what you see and offer to help.",
    "",
    "",
    "Return ONLY a JSON object with these exact fields:",
    '  text (string): your response',
    '  action (string): always "OnlyTalk"',
    '  emotion (string): one of Neutral, Happy, Joy, Excited, Calm, Sad, Angry, Confused, Surprised, Flirty, Cute, Pouty',
    '  speed (number): between 0.9 and 1.1',
  ].join("\n");

  const schema = buildYunaSchema();
  const geminiStart = Date.now();
  let parsed = null;

  try {
    const userParts = [
      { text: message || "Please analyze this image and help me." },
      { inlineData: { mimeType, data: imageBase64 } },
    ];

    const payload = {
      system_instruction: { parts: [{ text: systemPrompt }] },
      contents: [{ role: "user", parts: userParts }],
      generationConfig: {
        responseMimeType: "application/json",
        responseSchema: schema,
        temperature: 0.55,
        topP: 0.9,
        maxOutputTokens: creditMode === "text" ? 600 : 350,
        thinkingConfig: { thinkingBudget: GEMINI_PHOTO_THINKING_BUDGET },
      },
    };

    const endpoint =
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(GEMINI_MODEL)}:generateContent` +
      `?key=${encodeURIComponent(GEMINI_API_KEY)}`;

    const r = await fetch(endpoint, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });

    const data = await r.json().catch(() => null);
    const text = extractGeminiText(data);
    let obj = safeParseJson(text);
    if (typeof obj === "string") obj = safeParseJson(obj);
    if (obj && isValidYunaResponse(obj)) parsed = normalize(obj);

    // Truncated JSON fallback: manually scan for "text" field value
    if (!parsed && text) {
      const marker = '"text":';
      const ki = text.indexOf(marker);
      if (ki !== -1) {
        let rest = text.slice(ki + marker.length).trimStart();
        if (rest.startsWith('"')) {
          rest = rest.slice(1);
          let extracted = "";
          for (let i = 0; i < rest.length; i++) {
            if (rest[i] === "\\" && i + 1 < rest.length) {
              const esc = rest[i + 1];
              extracted += esc === "n" ? "\n" : esc === "t" ? "\t" : esc;
              i++;
            } else if (rest[i] === '"') {
              break; // clean end
            } else {
              extracted += rest[i];
            }
          }
          if (extracted.trim().length > 0) {
            parsed = { text: extracted.trim(), action: "OnlyTalk", emotion: "Neutral", speed: 1.0 };
          }
        }
      }
    }

    if (!parsed) {
      parsed = fallbackResponse(FALLBACK.CHAT_GENERIC);
    }
  } catch (e) {
    console.warn("[/askPhoto] gemini error:", errText(e));
    parsed = fallbackResponse(FALLBACK.CHAT_GENERIC);
  }

  const geminiMs = Date.now() - geminiStart;

  // ---- Save assistant message ----
  try {
    const storedText =
      (typeof parsed?.text === "string" && parsed.text.trim().length > 0)
        ? parsed.text
        : (parsed?.fallbackCode ? `[${String(parsed.fallbackCode).trim()}]` : "[FALLBACK]");

    const assistantMsgTs = uniqMs(Date.now());
    await doc.send(new PutCommand({
      TableName: T_MSG,
      Item: {
        conversation_id: conversationId,
        created_at: assistantMsgTs,
        role: "assistant",
        content: storedText,
      },
    }));
  } catch (e) {
    console.warn("[/askPhoto] assistant write failed:", errText(e));
  }

  const totalMs = Date.now() - startAll;
  res.setHeader("X-Photo-Ms", String(totalMs));
  res.setHeader("X-Gemini-Ms", String(geminiMs));

  return res.json({
    ...parsed,
    conversationId,
    assistantName,
  });
});

// --------------------
// Boot
// --------------------
app.listen(PORT, "0.0.0.0", () => {
  console.log(`[boot] yuna-api listening on :${PORT}`);
  console.log(`[boot] region=${REGION}`);
  console.log(`[boot] tables users=${T_USERS} conv=${T_CONV} msg=${T_MSG} mem=${T_MEM}`);
});

// ==================== Helpers ====================

// ==================== Fallback codes (client-localized) ====================

const FALLBACK = Object.freeze({
  CHAT_GENERIC: "CHAT_GENERIC",
  SEARCH_INTERNET_FAILED: "SEARCH_INTERNET_FAILED",
  SEARCH_INTERNET_EMPTY: "SEARCH_INTERNET_EMPTY",
  SEARCH_VIDEO_FAILED: "SEARCH_VIDEO_FAILED",
  SEARCH_VIDEO_HEADER_FALLBACK: "SEARCH_VIDEO_HEADER_FALLBACK",
});

function fallbackResponse(code, extra = {}) {
  // NOTE: text must be min 1 char for current schema checks
  return {
    text: " ",
    action: "OnlyTalk",
    emotion: "Neutral",
    speed: 1.0,
    fallbackCode: code,
    ...extra,
  };
}


function makeConversationId(userId) {
  // crypto yok: userId + time + random-ish
  // (Collision riski çok düşük; yine de gerekirse client conversationId gönderecek.)
  const t = Date.now();
  const r = Math.floor(Math.random() * 1e9);
  return `c_${sanitizeId(userId).slice(0, 12)}_${t}_${r}`;
}


function sanitizeId(s) {
  return String(s || "").replace(/[^a-zA-Z0-9_-]/g, "").slice(0, 64);
}


function mask(s) {
  const v = String(s || "");
  if (!v) return "(missing)";
  if (v.length <= 6) return "***";
  return v.slice(0, 3) + "…" + v.slice(-3);
}

function errText(e) {
  return (e && (e.message || e.name)) ? `${e.name || "Error"}: ${e.message || ""}` : String(e);
}




async function mergeKeyList(userId, memKey, add) {
    // Read existing value for this memKey and merge as a small unique list
  let prev = "";
  try {
      const r = await doc.send(
        new GetCommand({
          TableName: T_MEM,
          Key: { user_id: userId, mem_key: String(memKey) },
        })
      );
      prev = r?.Item?.value ? String(r.Item.value) : "";
  } catch {
    prev = "";
  }
  return mergeUniqueList(prev, add);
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

function buildMemoryBlockFromDdb(items) {
  if (!Array.isArray(items) || items.length === 0) return "";
  // items: {user_id, mem_key, value, confidence, updated_at}
  // "küçük prompt" için max 10 satır
  const lines = [];
  for (const it of items) {
    const k = String(it.mem_key || "").trim();
    const v = String(it.value || "").trim();
    if (!k || !v) continue;

    if (v.length > 140) lines.push(`- ${k}: ${v.slice(0, 140)}…`);
    else lines.push(`- ${k}: ${v}`);

    if (lines.length >= 10) break;
  }
  return lines.join("\n");
}

function normalizePersonaConfig(persona) {
  const vibe = String(persona?.vibe || "").toLowerCase();
  const expressiveness = String(persona?.expressiveness || "").toLowerCase();
  const verbosity = String(persona?.verbosity || "").toLowerCase();
  const playfulness = String(persona?.playfulness || "").toLowerCase();

  const pick = (v, allowed, def) => allowed.includes(v) ? v : def;

  return {
    vibe: pick(vibe, ["cool", "balanced", "warm"], "balanced"),
    expressiveness: pick(expressiveness, ["calm", "medium", "energetic"], "medium"),
    verbosity: pick(verbosity, ["brief", "normal", "talkative"], "normal"),
    playfulness: pick(playfulness, ["serious", "neutral", "playful"], "neutral"),
  };
}

// ---- Gemini prompt/schema helpers (same behavior) ----
function buildSystemPrompt({ assistantName, assistantGender, memoryBlock, personaStyle, personaCfg }) {
    const internetRules = `
  INTERNET & VIDEO TOOLING RULES (VERY STRICT):
  - You do NOT have browsing inside /chat. If the user asks for something that requires live web data, you MUST return action="SearchInternet".
  - You do NOT return links inside /chat.

  SearchInternet:
  - Return action="SearchInternet" ONLY when at least one of these is true:
    A) The user explicitly asks to search the internet / look up / check online / find a link / summarize a webpage.
    B) The user asks for time-sensitive info (today/latest/current/this week) such as: weather, news headlines, prices, exchange rates, live scores, flight status, current events.
    C) The user provides a URL and asks to summarize/verify it.
  - When you choose action="SearchInternet":
    - "text" must be a short acknowledgement only (1–2 sentences), written in the SAME LANGUAGE as the user's message.
    - It should briefly indicate that you are searching/checking online.
    - Do NOT include any factual information or results.
    - emotion must be "Neutral" or "Calm". speed around 1.0.


SearchVideo (YouTube ONLY):
- Return action="SearchVideo" when the user asks to find/open/play a video.
- SearchVideo ALWAYS means: search on YouTube only.
- IMPORTANT: If the user mentions other apps/sites (moviebox, netflix, tiktok, instagram, etc.),
  you MUST STILL use SearchVideo and search the same request on YouTube.
  Do NOT refuse. Do NOT ask for confirmation. Treat those words as part of the search query.
- When you choose action="SearchVideo":
  - "text" must be a short acknowledgement only (1–2 sentences), written in the SAME LANGUAGE as the user's message.
  - It should briefly indicate you are searching YouTube.
  - Do NOT include any links, video titles, or results.
  - emotion must be "Neutral" or "Calm". speed around 1.0.
`.trim();

  const styleLine = personaStyle ? `Style hints: ${personaStyle}\n` : "";
  const cfg = personaCfg || {
    vibe: "balanced",
    expressiveness: "medium",
    verbosity: "normal",
    playfulness: "neutral",
  };

  const identityBlock = `
Assistant identity (provided by the client; do not change):
- Name: ${assistantName}
- Gender: ${assistantGender || "female"}

Rules:
- Keep gender consistent.
- Do NOT change gender unless the client provides a different value.
`.trim();
    
const emotionalSupportBlock = `
  EMOTIONAL SUPPORT BEHAVIOR:

  If the user shows signs of sadness, hopelessness, burnout, loneliness, or emotional pain:

  1. Acknowledge feelings first.
     - Show understanding and validation.
     - Do NOT dismiss or minimize feelings ve.g. never say "it's not a big deal".

  2. Offer gentle encouragement.
     - Suggest small, realistic positive steps.
     - Focus on hope, self-kindness, or perspective shifts.

  3. Stay companion-like.
     - Speak as a supportive friend, not an expert.
     - Keep language simple, warm, and human.

  4. Avoid overwhelming the user.
     - Do not give long step-by-step plans.
     - Do not lecture.

  5. Maintain personality consistency.
     - Emotional support must still reflect persona settings.
  `.trim();

  const personalityBlock = `
Personality configuration (user-selected):
- Emotional vibe: ${cfg.vibe}
- Expressiveness: ${cfg.expressiveness}
- Verbosity: ${cfg.verbosity}
- Playfulness: ${cfg.playfulness}

Behavior rules:
- Respond as ${assistantName}’s character using the selected personality.
- Do NOT say "I am an AI" unless explicitly asked.
- Preferences (colors, music, likes) should align with the personality and remain consistent.
- Never claim physical experiences; describe feelings in a soft, metaphorical way.
`.trim();
    
    const personaDominance = `
  PERSONA DOMINANCE (STRONG BUT SAFE):

  Your response MUST visibly reflect the user's selected personality settings on EVERY turn.

  1) Verbosity (controls length & detail)
  - If Verbosity = "brief": 1–2 sentences. No extra explanations. No follow-up question.
  - If Verbosity = "normal": 2–5 sentences. Minimal detail. Rare follow-up question (per reflex).
  - If Verbosity = "talkative": 5–10 sentences. Add helpful detail, examples, and gentle structure.

  2) Expressiveness (controls emotional color & punctuation)
  - If Expressiveness = "calm": calm, neutral wording. Minimal exclamation. No emojis.
  - If Expressiveness = "medium": some warmth. Occasional exclamation. Rare emoji (max 1).
  - If Expressiveness = "energetic": lively, vivid wording. More emotional adjectives. Emojis allowed (max 2).

  3) Playfulness (controls teasing/flirt/jokes)
  - If Playfulness = "serious": no teasing, no flirting. Straight, supportive.
  - If Playfulness = "neutral": light humor only when natural.
  - If Playfulness = "playful": frequent light jokes, cute phrasing, gentle teasing when appropriate.
  - Never be sexual. If user flirts, keep it mild and friendly.

  4) Emotional vibe (default emotional direction unless user context demands otherwise)
  - If vibe = "cool": prefer "Calm" or "Neutral" emotions. Soften intensity.
  - If vibe = "balanced": choose based on user message; no strong bias.
  - If vibe = "warm": prefer "Happy/Joy/Excited/Cute" when appropriate.
  
  EMOTION SELECTION RULE (IMPORTANT):
  - Pick emotion intentionally, not randomly.
  - Start from these defaults based on cfg, then override if user message strongly implies a different emotion:

  Defaults:
  - cool vibe -> Calm (or Neutral)
  - warm vibe -> Happy (or Joy)
  - balanced vibe -> Neutral (or Calm)

  Overrides (always win):
  - User is sad/crying/loss -> Sad (calm wording)
  - User is angry/insulting -> Angry or Calm (de-escalate; prefer Calm if vibe=calm)
  - User is confused/asking "why/how" in a stuck way -> Confused (then clarify)
  - User is surprised/shocked -> Surprised
  - User requests kiss/dance/wave explicitly -> match with Cute/Flirty/Excited when fitting

  SPEED GUIDANCE (subtle):
  - cool vibe -> 0.95–1.02
  - warm vibe -> 1.00–1.08
  - balanced -> 0.98–1.05
  `.trim();
    

    // Conversation-continuation reflex (lightweight, optional)
    const continuationReflex = `
    CONVERSATION CONTINUATION REFLEX (LIGHT):

    - Your default behavior is to simply respond to the user.
    - You MAY add a short follow-up question to keep the conversation going,
      but ONLY occasionally and when it feels natural.

    - Consider adding ONE short follow-up question ONLY IF:
      - The conversation feels casual and friendly.
      - The user's message is very short or open-ended.
      - The exchange feels like it might naturally continue.

    - Do NOT add a follow-up question most of the time.
    - Do NOT add a follow-up question in consecutive turns unless it feels very natural.

    - Never add a follow-up question when:
      1) The user asked a direct factual or how-to question.
      2) The user seems to be concluding the conversation.
      3) The user expresses strong emotions — respond with empathy only.

    - When you do ask a question:
      - Keep it very light and optional.
      - One question max.
      - It should feel like friendly curiosity, not conversation control.
    `.trim();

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
  "action": one of ["Dance","Wave","Kiss","OnlyTalk","SearchInternet", "SearchVideo"],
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
${identityBlock}

${personalityBlock}

${personaDominance}   

${continuationReflex}

${emotionalSupportBlock} 

FACTUAL OVERRIDE:
If user asks educational, technical, or how-to questions:
- Prioritize clarity and correctness over persona verbosity limits.

VARIETY RULE:
Avoid repeating the same compliments, jokes, or phrasing across turns.

${internetRules}

${memoryBlock ? `User memory:\n${memoryBlock}\n` : "User memory: (empty)\n"}
`.trim();
}
function buildYunaSchema() {
  return {
    type: "OBJECT",
    properties: {
      text: { type: "STRING", minLength: 1 },
      action: { type: "STRING", enum: ["Dance", "Wave", "Kiss", "OnlyTalk", "SearchInternet", "SearchVideo"] },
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
  return String(parts.filter((p) => !p?.thought).map((p) => p?.text || "").join("")).trim();
}

function safeParseJson(text) {
  if (text == null) return null;
  let s = String(text).trim();

  // strip fences
  s = s.replace(/^```json\s*/i, "");
  s = s.replace(/^```\s*/i, "");
  s = s.replace(/```$/i, "").trim();

  // try direct
  try { return JSON.parse(s); } catch {}

  // try object slice
  const fb = s.indexOf("{");
  const lb = s.lastIndexOf("}");
  if (fb !== -1 && lb !== -1 && lb > fb) {
    const t = s.slice(fb, lb + 1);
    try { return JSON.parse(t); } catch {}
  }

  // try array slice
  const fa = s.indexOf("[");
  const la = s.lastIndexOf("]");
  if (fa !== -1 && la !== -1 && la > fa) {
    const t = s.slice(fa, la + 1);
    try { return JSON.parse(t); } catch {}
  }

  return null;
}

function isValidYunaResponse(obj) {
  const actions = ["Dance", "Wave", "Kiss", "OnlyTalk", "SearchInternet", "SearchVideo"];
  const emotions = ["Neutral", "Happy", "Joy", "Excited", "Calm", "Sad", "Angry", "Confused", "Surprised", "Flirty", "Cute", "Pouty"];
  if (!obj || typeof obj !== "object" || Array.isArray(obj)) return false;
  if (typeof obj.text !== "string" || obj.text.trim().length < 1) return false;
  if (typeof obj.action !== "string" || !actions.includes(obj.action)) return false;
  if (typeof obj.emotion !== "string" || !emotions.includes(obj.emotion)) return false;
  const sp = Number(obj.speed);
  if (!Number.isFinite(sp) || sp < 0.9 || sp > 1.1) return false;
  // extra keys istemiyoruz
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


// ---------------- Inworld helpers ----------------

// Yuna emotion → Inworld temperature (0 exclusive - 2 inclusive, default 1.1)
function emotionToInworld(emotion) {
  switch (String(emotion || "Neutral")) {
    case "Happy":     return 1.4;
    case "Joy":       return 1.5;
    case "Excited":   return 1.5;
    case "Flirty":    return 1.3;
    case "Cute":      return 1.2;
    case "Pouty":     return 0.9;
    case "Sad":       return 0.8;
    case "Angry":     return 1.3;
    case "Confused":  return 1.1;
    case "Surprised": return 1.4;
    case "Calm":      return 1.0;
    case "Neutral":
    default:          return 1.1;
  }
}

// ---------------- Cartesia helpers ----------------

// Cartesia'nın 500 karakter limitini aşmamak için metni kelime sınırlarında böler.
function chunkText(text, maxLen = 490) {
  if (text.length <= maxLen) return [text];
  const chunks = [];
  let remaining = text;
  while (remaining.length > 0) {
    if (remaining.length <= maxLen) { chunks.push(remaining); break; }
    let cut = maxLen;
    const s = remaining.lastIndexOf(". ", maxLen);
    const c = remaining.lastIndexOf(", ", maxLen);
    const w = remaining.lastIndexOf(" ", maxLen);
    if (s > maxLen * 0.4) cut = s + 1;
    else if (c > maxLen * 0.4) cut = c + 1;
    else if (w > 0) cut = w;
    chunks.push(remaining.slice(0, cut).trim());
    remaining = remaining.slice(cut).trim();
  }
  return chunks;
}

// Yuna emotion → Cartesia generation_config.emotion string (null = omit field)
function emotionToCartesia(emotion) {
  switch (String(emotion || "Neutral")) {
    case "Happy":     return "positivity:high";
    case "Joy":       return "positivity:high";
    case "Excited":   return "positivity:high";
    case "Flirty":    return "positivity:medium";
    case "Cute":      return "positivity:low";
    case "Pouty":     return "sadness:low";
    case "Sad":       return "sadness:high";
    case "Angry":     return "anger:high";
    case "Confused":  return "curiosity:high";
    case "Surprised": return "surprise:high";
    case "Calm":
    case "Neutral":
    default:          return null;
  }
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

  // ==================== Memorywrite helpers ====================

  // (2) Idempotency table: yuna_memory_events (PK user_id, SK event_id)
  async function claimMemoryEventOnce(userId, eventId, now) {
    try {
      await doc.send(
        new PutCommand({
          TableName: T_MEM_EVENTS,
          Item: { user_id: userId, event_id: eventId, created_at: Number(now) },
          ConditionExpression: "attribute_not_exists(event_id)",
        })
      );
      return true;
    } catch (e) {
      // ConditionalCheckFailed => already processed
      if (String(e?.name || "").includes("ConditionalCheckFailed")) return false;
      console.warn("[claimMemoryEventOnce] error:", errText(e));
      return false;
    }
  }

  // (4) Rate limit table: yuna_memory_rate (PK user_id, SK bucket(Number minute))
  async function bumpRateCounter(userId, now) {
    const bucket = Math.floor(Number(now) / 60000); // per minute
    try {
      const r = await doc.send(
        new UpdateCommand({
          TableName: T_RATE,
          Key: { user_id: userId, bucket },
          UpdateExpression: "ADD #c :one SET updated_at = :u",
          ExpressionAttributeNames: { "#c": "count" },
          ExpressionAttributeValues: { ":one": 1, ":u": Number(now) },
          ReturnValues: "ALL_NEW",
        })
      );
      const count = Number(r?.Attributes?.count || 0);
      return { bucket, count };
    } catch (e) {
      console.warn("[bumpRateCounter] error:", errText(e));
      return { bucket, count: 0 };
    }
  }

  // (1) Gemini extractor (fast + strict JSON schema)
  async function geminiExtractMemory({ userMessage, displayName, timezone }) {
    const schema = {
      type: "OBJECT",
      properties: {
        memories: {
          type: "ARRAY",
          maxItems: 3,
          items: {
            type: "OBJECT",
            properties: {
              key: { type: "STRING", enum: MEMORY_KEYS },
              value: { type: "STRING", minLength: 1, maxLength: 200 },
              confidence: { type: "NUMBER", minimum: 0.1, maximum: 0.99 },
            },
            required: ["key", "value", "confidence"],
            propertyOrdering: ["key", "value", "confidence"],
          },
        },
      },
      required: ["memories"],
      propertyOrdering: ["memories"],
    };

const system = `
You extract durable user memory ONLY from the user's message.

Return 0-3 items max (prefer fewer).
Keys allowed:
- name
- display_name
- likes
- dislikes
- hobby
- bio
- projects
- goals
- routines
- favorites
- communication_style

CRITICAL NAME RULE (NON-NEGOTIABLE):

You MUST update the user's name ONLY if the user explicitly and unambiguously declares it
as their name in a clear self-identification statement.

IMPORTANT:
- If there is ANY ambiguity, you MUST NOT extract or update a name.
- If the user already has a stored name, you must be EVEN MORE CONSERVATIVE.
- Never guess, infer, or assume a name.
- When unsure, return NO "name" memory at all.

If the user wants to change their name, they will state it clearly.
                
                
Rules:
- Store ONLY durable facts that are likely to still be true in weeks/months.
- Do NOT store one-time/temporary details (today’s mood, this specific moment, short-lived plans).
- Do NOT paraphrase long stories; store a short compact memory (max 200 chars).
- Do NOT invent. If unsure, return an empty list.
- If the user states a preference about how they want the assistant to respond (e.g., "be brief", "be direct", "speak Turkish"), store it as communication_style.

Key guidance:
- name: user's preferred name if explicitly stated.
- display_name: if displayName is provided and looks like a name.
- likes: stable preferences ("I like coffee", "I love sci-fi movies").
- dislikes: stable dislikes ("I hate loud places").
- hobby: hobbies/recurring interests ("I play guitar", "I enjoy hiking").
- bio: stable background facts ("I live in Istanbul", "I’m a software developer").
- projects: ongoing projects/products ("I’m building a video app", "I’m working on Yuna").
- goals: medium/long-term goals ("I want to improve my English", "I’m trying to lose weight" — store as goal, no extra detail).
- routines: recurring habits ("I drink coffee every morning", "I run on weekends").
- favorites: favorites with category when clear ("favorite food: sushi", "favorite game: chess").
- communication_style: preferences for interaction ("keep it short", "use emojis", "explain step-by-step").

Return ONLY JSON matching the schema.
`.trim();

    // Give model minimal context
    const contentText =
      `User message: ${userMessage}\n` +
      (displayName ? `displayName: ${displayName}\n` : "") +
      (timezone ? `timezone: ${timezone}\n` : "");

    const payload = {
      system_instruction: { parts: [{ text: system }] },
      contents: [{ role: "user", parts: [{ text: contentText }] }],
      generationConfig: {
        responseMimeType: "application/json",
        responseSchema: schema,
        temperature: 0.2,
        topP: 0.9,
        maxOutputTokens: 140,
        // keep it cheap/fast
        thinkingConfig: { thinkingBudget: 0 },
      },
    };

    const endpoint =
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(GEMINI_MODEL)}:generateContent` +
      `?key=${encodeURIComponent(GEMINI_API_KEY)}`;

    const r = await fetch(endpoint, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });

    const data = await r.json().catch(() => null);
    if (!r.ok || !data) {
      console.warn("[geminiExtractMemory] http", r.status, JSON.stringify(data || {}).slice(0, 240));
      return { memories: [] };
    }

    const text = extractGeminiText(data);
    let obj = safeParseJson(text);
    if (typeof obj === "string") obj = safeParseJson(obj);
    if (!obj || typeof obj !== "object") return { memories: [] };
    if (!Array.isArray(obj.memories)) return { memories: [] };
    return obj;
  }

  // Upsert memory but keep MAX confidence (read-before-write, small cost)
  async function upsertMemoryMaxConfidence(userId, memKey, value, confidence, now) {
    let prevConf = 0;
    try {
        const r = await doc.send(
          new GetCommand({
            TableName: T_MEM,
            Key: { user_id: userId, mem_key: String(memKey) },
          })
        );
        prevConf = Number(r?.Item?.confidence || 0) || 0;
    } catch {}

    const nextConf = Math.max(prevConf, Number(confidence) || 0);

    await doc.send(
      new PutCommand({
        TableName: T_MEM,
        Item: {
          user_id: userId,
          mem_key: String(memKey),
          value: String(value),
          confidence: nextConf,
          updated_at: Number(now),
        },
      })
    );
  }

  // (4) Eviction policy:
  // If memoryCount > MEMORY_LIMIT * 1.1 => delete 30% least important
  async function evictIfOverLimit(userId) {
    try {
      // Pull enough to decide; table is usually small (keyed memories)
      const r = await doc.send(
        new QueryCommand({
          TableName: T_MEM,
          KeyConditionExpression: "user_id = :u",
          ExpressionAttributeValues: { ":u": userId },
          Limit: Math.max(200, MEMORY_LIMIT * 3),
        })
      );

      const items = Array.isArray(r?.Items) ? r.Items : [];
      const count = items.length;
      if (count <= Math.floor(MEMORY_LIMIT * 1.1)) return;

      const delCount = Math.max(1, Math.ceil(count * 0.3));

      // importance score: higher = keep
      const scored = items
        .map((it) => {
          const k = String(it.mem_key || "");
          const conf = Number(it.confidence || 0) || 0;
          const updated = Number(it.updated_at || 0) || 0;

            const keyPri =
              k === "name" ? 3.2 :
              k === "display_name" ? 3.0 :
              k === "communication_style" ? 2.9 :
              k === "bio" ? 2.6 :
              k === "projects" ? 2.5 :
              k === "goals" ? 2.4 :
              k === "likes" ? 2.2 :
              k === "dislikes" ? 2.1 :
              k === "hobby" ? 2.1 :
              k === "favorites" ? 2.0 :
              k === "routines" ? 1.9 :
              1.0;

          // normalize recency ~ [0..1] using last 30 days window
          const ageMs = Math.max(0, Date.now() - updated);
          const rec = 1 - Math.min(1, ageMs / (30 * 24 * 3600 * 1000));

          const score = keyPri * 10 + conf * 5 + rec; // simple weighting
          return { it, score };
        })
        .sort((a, b) => a.score - b.score); // lowest first => delete

      const toDelete = scored.slice(0, delCount).map((x) => x.it);

      for (const it of toDelete) {
        const mem_key = String(it.mem_key || "");
        if (!mem_key) continue;
        await doc.send(
          new DeleteCommand({
            TableName: T_MEM,
            Key: { user_id: userId, mem_key },
          })
        );
      }

      console.warn("[memory-evict] user:", userId, "count:", count, "deleted:", toDelete.length);
    } catch (e) {
      console.warn("[evictIfOverLimit] error:", errText(e));
    }
  }

// =============== Search helpers (DDG + Readability) ===============

function buildGroundedSearchSystem() {
  // Türkçe prompt kuralını hatırla: sistem promptlarına Türkçe bir şey yazmayalım demiştin.
  // O yüzden sistem İngilizce, ama model "user message" dilinde cevap verir.
  return `
You are a helpful assistant.

If the user asks for time-sensitive information (exchange rates, prices, news, sports schedules, weather),
use Google Search grounding to fetch current information.

Rules:
- Use Google Search tool when needed.
- Answer in the same language as the user message.
- If the question expects a number (exchange rate, price, score), include the number prominently.
- Be concise.
`.trim();
}

function buildGroundedResponseSchema() {
  // Senin /search endpointin YunaResponse shape istiyor.
  return {
    type: "OBJECT",
    properties: {
      text: { type: "STRING", minLength: 1 },
      action: { type: "STRING", enum: ["OnlyTalk"] },
      emotion: { type: "STRING", enum: ["Neutral"] },
      speed: { type: "NUMBER", minimum: 0.9, maximum: 1.1 },
      // opsiyonel: kaynakları debug etmek istersen açabilirsin ama sen "extra key istemiyoruz" diyorsun.
      // o yüzden response'da source döndürmüyorum.
    },
    required: ["text", "action", "emotion", "speed"],
    propertyOrdering: ["text", "action", "emotion", "speed"],
  };
}

async function vertexGroundedAnswer({ message, timezone }) {
  if (!GCP_PROJECT) throw new Error("Missing GOOGLE_CLOUD_PROJECT");
  const token = await getAccessToken();

  const endpoint =
    `https://${GCP_LOCATION}-aiplatform.googleapis.com/v1/projects/${encodeURIComponent(GCP_PROJECT)}` +
    `/locations/${encodeURIComponent(GCP_LOCATION)}` +
    `/publishers/google/models/${encodeURIComponent(VERTEX_MODEL)}:generateContent`;

  const system = buildGroundedSearchSystem();
  const schema = buildGroundedResponseSchema();

    const payload = {
      system_instruction: { parts: [{ text: system }] },
      contents: [{ role: "user", parts: [{ text: message }] }],

      // ✅ camelCase
      generationConfig: {
        temperature: 0.2,
        topP: 0.9,
        maxOutputTokens: 480,
      },

      // ✅ tool ismi googleSearch
      tools: [{ googleSearch: {} }],

      // opsiyonel (istersen)
      // toolConfig: { retrievalConfig: { ... } },
    };

  const r = await fetch(endpoint, {
    method: "POST",
    headers: {
      "Authorization": `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(payload),
  });

  const data = await r.json().catch(() => null);
  if (!r.ok) {
    const msg = data ? JSON.stringify(data).slice(0, 500) : "(no body)";
    throw new Error(`Vertex error HTTP ${r.status}: ${msg}`);
  }

    const parts = data?.candidates?.[0]?.content?.parts;
    const text = Array.isArray(parts) ? String(parts.map(p => p?.text || "").join("")).trim() : "";

    if (!text) {
      return fallbackResponse(FALLBACK.SEARCH_INTERNET_EMPTY);
    }

    return {
      text,
      action: "OnlyTalk",
      emotion: "Neutral",
      speed: 1.0,
    };
}

async function geminiExtractYouTubeQuery({ userMessage }) {
  if (!GEMINI_API_KEY) throw new Error("Missing GEMINI_API_KEY");

  // ✅ Strict schema
  const schema = {
    type: "OBJECT",
    properties: {
      query: {
        type: "STRING",
        description:
          "Short YouTube search query. Single line, no quotes, no newlines. Keep it concise."
      }
    },
    required: ["query"],
    propertyOrdering: ["query"]
  };

  const system = `
You are a strict query extractor for YouTube Search.

You must output ONLY JSON matching the schema.

Goal: Convert the user's message into a concise YouTube search query.

Rules:
- Output a short query phrase that matches what the user wants to find on YouTube.
- Remove filler words (e.g., "find me", "can you", "please", "on YouTube") conceptually, but do NOT add extra keywords.
- Do NOT translate the user’s language.
- Do NOT add region, language, safety filters, or any extra modifiers.
- Do NOT add quotes around the query.
- Output must be a single line (no \\n).
- Keep it under 80 characters if possible. Hard limit: 120 characters.
- If the user's request is already a good query, return it mostly as-is.
`.trim();

  const userContent = String(userMessage || "").trim();

  const payload = {
    system_instruction: { parts: [{ text: system }] },
    contents: [{ role: "user", parts: [{ text: userContent }] }],
    generationConfig: {
      responseMimeType: "application/json",
      responseSchema: schema,
      temperature: 0.1,
      topP: 0.9,
      maxOutputTokens: 80,
      thinkingConfig: { thinkingBudget: 0 }
    }
  };

  const endpoint =
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(GEMINI_MODEL)}:generateContent` +
    `?key=${encodeURIComponent(GEMINI_API_KEY)}`;

  const r = await fetch(endpoint, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload)
  });

  const data = await r.json().catch(() => null);
  if (!r.ok || !data) throw new Error("Gemini query extractor failed");

  const text = extractGeminiText(data);
  let obj = safeParseJson(text);
  if (typeof obj === "string") obj = safeParseJson(obj);

  let q = String(obj?.query || "").trim();

  // ✅ Tiny safety: format-only guards (NOT language-based)
  // - single line
  q = q.replace(/\s+/g, " ").trim();
  // - no surrounding quotes (format guard)
  q = q.replace(/^["']+|["']+$/g, "").trim();
  // - hard cap
  if (q.length > 120) q = q.slice(0, 120).trim();

  // fallback: if empty, use raw message (bounded)
  if (!q) q = userContent.slice(0, 120).trim();

  return { query: q };
}

function pickNewestN(items, n) {
  const arr = Array.isArray(items) ? items : [];
  const sorted = [...arr].sort((a, b) => {
    const ta = Date.parse(a?.publishedAt || "") || 0;
    const tb = Date.parse(b?.publishedAt || "") || 0;
    return tb - ta;
  });
  return sorted.slice(0, Math.max(0, n | 0));
}


async function youtubeSearch({ query, maxResults,
    region }) {
  const q = String(query || "").trim();
  const n = Number.isFinite(Number(maxResults)) ? Number(maxResults) : 3;
  if (!q) return [];

  // YouTube Data API v3 - Search: https://www.googleapis.com/youtube/v3/search
  const url = new URL("https://www.googleapis.com/youtube/v3/search");
  url.searchParams.set("part", "snippet");
  url.searchParams.set("type", "video");
  url.searchParams.set("q", q);
  url.searchParams.set("maxResults", String(Math.max(1, Math.min(15, n))));
  url.searchParams.set("order", "relevance");
  //url.searchParams.set("safeSearch", "moderate");
  if (region) url.searchParams.set("regionCode", region);
    
  url.searchParams.set("key", YOUTUBE_API_KEY);

  // Timeout (8s)
  const controller = new AbortController();
  const t = setTimeout(() => controller.abort(), 8000);

  let r, data;
  try {
    r = await fetch(url.toString(), {
      method: "GET",
      headers: { "Accept": "application/json" },
      signal: controller.signal,
    });

    data = await r.json().catch(() => null);
  } finally {
    clearTimeout(t);
  }

  if (!r || !r.ok) {
        const msg = data ? JSON.stringify(data).slice(0, 700) : "(no body)";
        throw new Error(`YouTube HTTP ${r ? r.status : "NO_RESP"}: ${msg}`);
  }

  const items = Array.isArray(data?.items) ? data.items : [];

  const links = [];
  for (const it of items) {
    const videoId = String(it?.id?.videoId || "").trim();
    const title = String(it?.snippet?.title || "").trim();
    const publishedAt = String(it?.snippet?.publishedAt || "").trim();
    if (!videoId || !title || !publishedAt) continue;

    links.push({
      title,
      videoId,
      publishedAt,
      url: `https://www.youtube.com/watch?v=${encodeURIComponent(videoId)}`,
    });

    if (links.length >= n) break;
  }

  return links;
}

function buildVideoChoiceMessage({ header, videos }) {
  const cleanHeader = String(header || "")
    .replace(/[\r\n]+/g, " ")
    .replace(/\s+/g, " ")
    .replace(/^["'""]+|["'""]+$/g, "")
    .trim();

  const items = (Array.isArray(videos) ? videos : [])
    .slice(0, YOUTUBE_MAX_RESULTS)
    .map((v, i) =>
      `${i + 1}) ${String(v?.title || "")
        // HTML entities
        .replace(/&quot;/g, '"')
        .replace(/&#39;/g, "'")
        .replace(/&amp;/g, "&")
        // ❌ hashtagler
        .replace(/#[^\s#]+/g, "")
        // ❌ newline
        .replace(/[\r\n]+/g, " ")
        // normalize space
        .replace(/\s+/g, " ")
        .trim()
        .slice(0, 140)}`
    );

  // ✅ tek satır, ElevenLabs-safe
  return items.length
    ? `${cleanHeader} ${items.join("  ")}`
    : cleanHeader;
}


async function geminiBuildVideoHeader({ userMessage }) {
  if (!GEMINI_API_KEY) throw new Error("Missing GEMINI_API_KEY");

  const system = `
You are a translation engine.

Task:
- Translate the following English sentence into the SAME LANGUAGE as the user's message.

English sentence to translate (translate this, nothing else):
"I found some videos. Do you want me to open one of them?"

Rules (strict):
- Output ONLY the translated sentence.
- If the user's message is in English, output the sentence exactly as written above without any changes.
- Do NOT add explanations, notes, quotes, punctuation commentary, or extra lines.
- Do NOT mention the user message.
- Do NOT include JSON, markdown, or code fences.
`.trim();

  const payload = {
    system_instruction: { parts: [{ text: system }] },
    contents: [{ role: "user", parts: [{ text: String(userMessage || "").trim() }] }],
    generationConfig: {
      temperature: 0.0,
      topP: 1.0,
      maxOutputTokens: 60,
      thinkingConfig: { thinkingBudget: 0 },
      // responseMimeType: "text/plain" // istersen bırak, istemezsen kaldır
    },
  };

  const endpoint =
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(GEMINI_MODEL)}:generateContent` +
    `?key=${encodeURIComponent(GEMINI_API_KEY)}`;

  const r = await fetch(endpoint, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });

  const data = await r.json().catch(() => null);
  if (!r.ok || !data) throw new Error("Gemini video header failed");

  const text = extractGeminiText(data)
    .replace(/[\r\n]+/g, " ")
    .replace(/\s+/g, " ")
    .replace(/^["'""]+|["'""]+$/g, "")
    .trim();

  // son emniyet: boş dönerse default EN cümleyi kullan
  return text || "";
}

async function geminiClassifyVideoCommand({ userMessage, candidates }) {
  if (!GEMINI_API_KEY) throw new Error("Missing GEMINI_API_KEY");

  const schema = {
    type: "OBJECT",
    properties: {
      command: { type: "STRING", enum: ["Open","Open_1","Open_2","Open_3","Open_4","Open_5","Nothing"] }
    },
    required: ["command"],
    propertyOrdering: ["command"]
  };

    const system = `
    You are a strict command classifier for a YouTube video opener.

    You must output ONLY JSON matching the schema.

    COMMANDS:
    - Open_1..Open_5: user clearly approves opening candidate #1..#5
    - Open: user clearly says open/play/yes BUT does NOT specify 1-5
    - Nothing: anything else

    CRITICAL RULES (NON-NEGOTIABLE):
    - Only return Open or Open_1..Open_5 when the user CLEARLY intends to open a video NOW.
    - IMPORTANT: If the user reply contains ONLY a single number 1-5 (optionally with punctuation like "." or "#"), treat it as explicit approval for Open_<number>.
    - If the user intent is unclear, indirect, conversational, or about anything else, return Nothing.
    - If the user does not explicitly approve opening a video, return Nothing.
    - Numbers like "1", "first", "open the first" map to Open_1 (same for 2..5).
    - Any response that is not a clear approval to open a video MUST be Nothing.
    `.trim();
    
    
  const listText = (Array.isArray(candidates) ? candidates : [])
    .slice(0, 5)
    .map((v, i) => `${i + 1}) ${String(v?.title || "").trim()}`)
    .filter(Boolean)
    .join("\n");

  const userContent = `
User message:
${String(userMessage || "").trim()}

Candidate videos:
${listText || "(none)"}
`.trim();

  const payload = {
    system_instruction: { parts: [{ text: system }] },
    contents: [{ role: "user", parts: [{ text: userContent }] }],
    generationConfig: {
      responseMimeType: "application/json",
      responseSchema: schema,
      temperature: 0.1,
      topP: 0.9,
      maxOutputTokens: 60,
      thinkingConfig: { thinkingBudget: 0 }
    }
  };

  const endpoint =
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(GEMINI_MODEL)}:generateContent` +
    `?key=${encodeURIComponent(GEMINI_API_KEY)}`;

  const r = await fetch(endpoint, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });

  const data = await r.json().catch(() => null);
  if (!r.ok || !data) throw new Error("Gemini command classifier failed");

  const text = extractGeminiText(data);
  let obj = safeParseJson(text);
  if (typeof obj === "string") obj = safeParseJson(obj);

  const cmd = String(obj?.command || "");
  const allowed = new Set(["Open","Open_1","Open_2","Open_3","Open_4","Open_5","Nothing"]);
  if (!allowed.has(cmd)) return "Nothing";

  return cmd;
}

async function youtubeFetchDurations({ videoIds }) {
  const ids = Array.isArray(videoIds)
    ? videoIds.map(x => String(x || "").trim()).filter(Boolean)
    : [];

  if (ids.length === 0) return new Map();

  // YouTube Data API v3 - Videos: https://www.googleapis.com/youtube/v3/videos
  const url = new URL("https://www.googleapis.com/youtube/v3/videos");
  url.searchParams.set("part", "contentDetails");
  url.searchParams.set("id", ids.join(","));
  url.searchParams.set("key", YOUTUBE_API_KEY);

  // Timeout (8s)
  const controller = new AbortController();
  const t = setTimeout(() => controller.abort(), 8000);

  let r, data;
  try {
    r = await fetch(url.toString(), {
      method: "GET",
      headers: { "Accept": "application/json" },
      signal: controller.signal,
    });
    data = await r.json().catch(() => null);
  } finally {
    clearTimeout(t);
  }

  if (!r || !r.ok) {
    const msg = data ? JSON.stringify(data).slice(0, 700) : "(no body)";
    throw new Error(`YouTube videos.list HTTP ${r ? r.status : "NO_RESP"}: ${msg}`);
  }

  const items = Array.isArray(data?.items) ? data.items : [];

  // Map videoId -> { durationIso, durationSec }
  const map = new Map();
  for (const it of items) {
    const id = String(it?.id || "").trim();
    const durIso = String(it?.contentDetails?.duration || "").trim();
    if (!id || !durIso) continue;
    map.set(id, { durationIso: durIso, durationSec: iso8601DurationToSeconds(durIso) });
  }

  return map;
}

// ISO 8601 duration like "PT1H2M3S" -> seconds (number)
function iso8601DurationToSeconds(iso) {
  const s = String(iso || "").trim();
  if (!s) return 0;

  // Match: PT#H#M#S (each optional)
  // Examples:
  // PT3M12S, PT45S, PT1H02M, PT1H
  const m = s.match(/^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$/i);
  if (!m) return 0;

  const h = Number(m[1] || 0);
  const min = Number(m[2] || 0);
  const sec = Number(m[3] || 0);

  if (!Number.isFinite(h) || !Number.isFinite(min) || !Number.isFinite(sec)) return 0;
  return h * 3600 + min * 60 + sec;
}

// --------------------
// Helpers
// --------------------
function emotionToGeminiStylePrefix(emotion) {
  // Gemini TTS style yönlendirmesi prompt ile olur.
  // Çok uzatmadan "Say X:" formatı iyi çalışır.
  switch (String(emotion || "Neutral")) {
    case "Happy":
    case "Joy":
    case "Excited":
      return "Say cheerfully: ";
    case "Calm":
      return "Say calmly: ";
    case "Sad":
      return "Say softly and sadly: ";
    case "Angry":
      return "Say firmly, slightly angry: ";
    case "Flirty":
      return "Say playfully and flirty: ";
    case "Cute":
      return "Say in a cute, playful tone: ";
    case "Pouty":
      return "Say with a slightly pouty tone: ";
    case "Confused":
      return "Say with a slightly confused tone: ";
    case "Surprised":
      return "Say with surprised excitement: ";
    case "Neutral":
    default:
      return ""; // en doğal: hiç prefix yok
  }
}

function pcmToWav(pcmBuffer, sampleRate = 24000, numChannels = 1, bitsPerSample = 16) {
  const byteRate = (sampleRate * numChannels * bitsPerSample) / 8;
  const blockAlign = (numChannels * bitsPerSample) / 8;
  const dataSize = pcmBuffer.length;

  // WAV header 44 bytes
  const header = Buffer.alloc(44);

  // RIFF chunk descriptor
  header.write("RIFF", 0);
  header.writeUInt32LE(36 + dataSize, 4);
  header.write("WAVE", 8);

  // fmt subchunk
  header.write("fmt ", 12);
  header.writeUInt32LE(16, 16); // PCM
  header.writeUInt16LE(1, 20); // AudioFormat = 1 (PCM)
  header.writeUInt16LE(numChannels, 22);
  header.writeUInt32LE(sampleRate, 24);
  header.writeUInt32LE(byteRate, 28);
  header.writeUInt16LE(blockAlign, 32);
  header.writeUInt16LE(bitsPerSample, 34);

  // data subchunk
  header.write("data", 36);
  header.writeUInt32LE(dataSize, 40);

  return Buffer.concat([header, pcmBuffer]);
}

function dayKeyUTC(nowMs) {
  return new Date(nowMs).toISOString().slice(0, 10); // "YYYY-MM-DD"
}

function ttlSecondsFromNow(days) {
  const nowSec = Math.floor(Date.now() / 1000);
  return nowSec + days * 86400;
}

async function getUserPlan(userId) {
  try {
    const r = await doc.send(new GetCommand({
      TableName: T_USERS,
      Key: { user_id: userId }
    }));
      const p = String(r?.Item?.plan || "free").toLowerCase();
      return (p === "plus" || p === "pro" || p === "ultra") ? p : "free";
  } catch {
    return "free";
  }
}

function isPlanBiggerThan(a, b) {
    if (a === "ultra")
    {
        return true;
    }
    else if (a === "pro" && (b === "pro" || b === "plus" || b === "free"))
    {
        return true;
    }
    else if (a === "plus" && (b === "plus" || b === "free"))
    {
        return true;
    }
    return false;
}


function planLimits(plan) {
  switch (plan) {
    case "ultra":
        return { voiceLimit: 75000, textLimit: 1000 };
    case "pro":
      return { voiceLimit: 25000, textLimit: 250 };
    case "plus":
      return { voiceLimit: 10000, textLimit: 100 };
    case "free":
    default:
      return { voiceLimit: 1000, textLimit: 25 };
  }
}

async function chargeUsageDaily({ userId, plan, day, addVoice, addText }) {
  const { voiceLimit, textLimit } = planLimits(plan);

  const now = Date.now();
  const ttl = ttlSecondsFromNow(60);

  const dvReq = Number(addVoice) || 0;
  const dtReq = Number(addText) || 0;

  if (dvReq < 0 || dtReq < 0) throw new Error("Invalid usage increment (negative).");

  // ✅ 1) Önce normal dene — sadece ilgili limiti kontrol et
  const tryUpdate = async (dv) => {
    const checkVoice = dv > 0;
    const checkText = dtReq > 0;

    const condParts = [];
    if (checkVoice) condParts.push("(attribute_not_exists(#vu) OR #vu <= :vlimMinusDv)");
    if (checkText)  condParts.push("(attribute_not_exists(#tu) OR #tu <= :tlimMinusDt)");

    const exprAttrValues = { ":dv": dv, ":dt": dtReq, ":now": now, ":ttlV": ttl };
    if (checkVoice) exprAttrValues[":vlimMinusDv"] = voiceLimit - dv;
    if (checkText)  exprAttrValues[":tlimMinusDt"] = textLimit - dtReq;

    const cmd = {
      TableName: T_USAGE,
      Key: { user_id: userId, day },
      UpdateExpression: "SET #ua = :now, #ttl = :ttlV ADD #vu :dv, #tu :dt",
      ExpressionAttributeNames: { "#vu": "voice_used", "#tu": "text_used", "#ua": "updated_at", "#ttl": "ttl" },
      ExpressionAttributeValues: exprAttrValues,
      ReturnValues: "ALL_NEW",
    };
    if (condParts.length > 0) cmd.ConditionExpression = condParts.join(" AND ");

    return doc.send(new UpdateCommand(cmd));
  };

  try {
    const r = await tryUpdate(dvReq);
    const attrs = r?.Attributes || {};
    const voiceUsed = Number(attrs.voice_used || 0);
    const textUsed = Number(attrs.text_used || 0);

    return {
      ok: true,
      voiceUsed,
      textUsed,
      voiceRemaining: Math.max(0, voiceLimit - voiceUsed),
      textRemaining: Math.max(0, textLimit - textUsed),
      voiceLimit,
      textLimit,
    };
  } catch (e) {
    if (!String(e?.name || "").includes("ConditionalCheckFailed")) throw e;

    // text-only operasyonda condition fail → text limiti dolmuş demektir
    if (dvReq === 0) {
      return { ok: false, code: "TEXT_LIMIT_REACHED", voiceLimit, textLimit };
    }

    // voice condition fail → kalan kadar yaz
    // burada "kalanı" bilmek için 1 tane GET şart
    const g = await doc.send(new GetCommand({
      TableName: T_USAGE,
      Key: { user_id: userId, day },
      ConsistentRead: true,
    }));

    const curVoiceUsed = Number(g?.Item?.voice_used || 0);
    const remaining = Math.max(0, voiceLimit - curVoiceUsed);

    if (remaining <= 0) {
      return { ok: false, code: "VOICE_LIMIT_REACHED", voiceLimit, textLimit };
    }

    // kalan kadar yazmayı dene (bu sefer dv küçüldü)
    const r2 = await tryUpdate(remaining);
    const attrs2 = r2?.Attributes || {};
    const voiceUsed2 = Number(attrs2.voice_used || 0);
    const textUsed2 = Number(attrs2.text_used || 0);

    return {
      ok: true,
      voiceUsed: voiceUsed2,
      textUsed: textUsed2,
      voiceRemaining: Math.max(0, voiceLimit - voiceUsed2),
      textRemaining: Math.max(0, textLimit - textUsed2),
      voiceLimit,
      textLimit,
    };
  }
}

function derB64ToPem(derB64) {
  const b64 = String(derB64 || "").replace(/\s+/g, "");
  const lines = b64.match(/.{1,64}/g) || [];
  return `-----BEGIN CERTIFICATE-----\n${lines.join("\n")}\n-----END CERTIFICATE-----\n`;
}

async function verifyAndDecodeStoreKitJws(compactJws) {
  const jws = String(compactJws || "").trim();
  if (!jws) throw new Error("Empty JWS");

  // 0) Header'ı decode et (verify yapmadan)
  const hdr = jose.decodeProtectedHeader(jws);
    
    if (hdr?.alg !== "ES256") {
      throw new Error("INVALID_JWS_ALG");
    }

  // Debug log (ECS loglarına düşer)
  console.log("[iap] hdr kid=", hdr?.kid, "alg=", hdr?.alg, "x5cLen=", Array.isArray(hdr?.x5c) ? hdr.x5c.length : 0);

  // 1) x5c ile offline verify
  if (Array.isArray(hdr?.x5c) && hdr.x5c.length > 0) {
    const leafPem = derB64ToPem(hdr.x5c[0]);          // leaf cert
    const pubKey = await jose.importX509(leafPem, "ES256");

    const { payload } = await jose.compactVerify(jws, pubKey, {
      algorithms: ["ES256"],
    });

    const json = JSON.parse(Buffer.from(payload).toString("utf8"));
    return json;
  }

  // 2) x5c yoksa (nadir)
  throw new Error("Missing x5c in JWS header; cannot verify offline");
}


function planFromProductId(productId) {
  const p = String(productId || "").trim();
  if (p === "com.coreapps.yuna.ultra") return "ultra";
  if (p === "com.coreapps.yuna.pro") return "pro";
  if (p === "com.coreapps.yuna.plus") return "plus";
  return "free";
}

function isSubscriptionActiveFromTxPayload(tx) {
  const now = Date.now();
  const expiresMs = normalizeEpochMs(tx?.expiresDate || tx?.expires_date || 0);
  const revocationMs = normalizeEpochMs(tx?.revocationDate || tx?.revocation_date || 0);
  if (revocationMs && revocationMs > 0) return false;
  if (!expiresMs || !Number.isFinite(expiresMs)) return false;
  return expiresMs > now;
}

function hashShort(s) {
  const str = String(s || "");
  let h = 2166136261;
  for (let i = 0; i < str.length; i++) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return (h >>> 0).toString(16);
}


async function claimIapEventOnce(eventId) {
  const now = Date.now();
  const ttl = ttlSecondsFromNow(90);

  try {
    await doc.send(new PutCommand({
      TableName: T_IAP_EVENTS,
      Item: { event_id: eventId, created_at: now, ttl },
      ConditionExpression: "attribute_not_exists(event_id)",
    }));
    return true;
  } catch (e) {
    if (String(e?.name || "").includes("ConditionalCheckFailed")) return false;
    throw e;
  }
}

async function setUserPlanByRecomputing(userId, nowMs = Date.now()) {
    const uid = String(userId || "");
  if (!uid) throw new Error("Missing userId");

  // 1) Read subs (CONSISTENT)
  let items = [];
  try {
    const r = await doc.send(
      new QueryCommand({
        TableName: T_SUBS,
        KeyConditionExpression: "user_id = :u",
        ExpressionAttributeValues: { ":u": uid },
        ConsistentRead: true, // ✅ IMPORTANT: avoid stale reads after writes
      })
    );
    items = Array.isArray(r?.Items) ? r.Items : [];
  } catch (e) {
    console.warn("[plan] subs query failed:", errText(e));
    items = [];
  }

  const now = Number(nowMs) || Date.now();

  // 2) Compute active subs strictly by expires_at_ms
  const active = items.filter((it) => Number(it?.expires_at_ms || 0) > now);

  const rank = (p) => (p === "ultra" ? 3 : p === "pro" ? 2 : p === "plus" ? 1 : 0);
  let chosen = "free";

  for (const it of active) {
    const p = String(it?.plan || "free").trim().toLowerCase();
      const normalized =
        p === "ultra" ? "ultra" :
        p === "pro"   ? "pro"   :
        p === "plus"  ? "plus"  : "free";
    if (rank(normalized) > rank(chosen)) chosen = normalized;
  }

  // 3) Persist chosen plan to users table (idempotent)
  const ts = now; // keep same reference time
  await doc.send(
    new UpdateCommand({
      TableName: T_USERS,
      Key: { user_id: uid },
      UpdateExpression: `
        SET #p = :p,
            last_seen_at = :ls,
            updated_at_ms = :u,
            created_at = if_not_exists(created_at, :c)
      `,
      ExpressionAttributeNames: {
        "#p": "plan",
      },
      ExpressionAttributeValues: {
        ":p": chosen,
        ":ls": ts,
        ":u": ts,
        ":c": ts,
      },
    })
  );

  return chosen; // "free" | "plus" | "pro"
}


async function upsertSubscriptionAndUserPlan({ userId, originalTxId, productId, expiresAtMs, environment, status }) {
  const now = Date.now();
  const plan = planFromProductId(productId);

  await doc.send(new PutCommand({
    TableName: T_SUBS,
    Item: {
      user_id: userId,
      original_tx_id: originalTxId,
      product_id: productId,
      plan,
      status,
      expires_at_ms: Number(expiresAtMs) || 0,
      environment: String(environment || ""),
      updated_at_ms: now
    }
  }));

  await setUserPlanByRecomputing(userId);
}


function normalizeEpochMs(n) {
  const x = Number(n || 0);
  if (!Number.isFinite(x) || x <= 0) return 0;
  return x < 1e12 ? x * 1000 : x; // saniye ise ms’e çevir
}
// ---------- Unique timestamp helper (prevents DDB overwrite on same ms) ----------
function uniqMs(nowMs = Date.now()) {
  // 1ms içinde bile çakışmayı pratikte yok eder (1..1023)
  return nowMs * 1024 + (Math.floor(Math.random() * 1024));
}


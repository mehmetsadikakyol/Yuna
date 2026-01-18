// Cloudflare Worker (module worker)
// Routes:
//  - POST https://<worker-url>/chat   (Gemini JSON)
//  - POST https://<worker-url>/tts    (ElevenLabs MP3)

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
      

    // ✅ allow both routes
    const isChat = url.pathname === "/chat";
    const isTts = url.pathname === "/tts";

    if (!isChat && !isTts) {
      return json({ error: "Not found" }, 404, request);
    }

    if (request.method !== "POST") {
      return json({ error: "Method not allowed" }, 405, request);
    }

    // ---- Simple Bearer auth (client -> worker) ----
    const auth = request.headers.get("Authorization") || "";
    const expected = `Bearer ${env.APP_AUTH_TOKEN || ""}`;
    if (!env.APP_AUTH_TOKEN || auth !== expected) {
      return json({ error: "Unauthorized" }, 401, request);
    }

    // -----------------------------
    // ✅ /tts  (ElevenLabs)
    // -----------------------------
    if (isTts) {
      // Expected JSON:
      // { "text": "Hello", "emotion": "Neutral", "speed": 1.0, "voiceId"?: "...", "modelId"?: "..." }
      const input = await request.json().catch(() => null);
      if (!input || typeof input.text !== "string" || input.text.trim().length === 0) {
        return json(
          { error: "Bad request. Expected JSON: { text: string, emotion?: string, speed?: number }" },
          400,
          request
        );
      }

      if (!env.ELEVENLABS_API_KEY) {
        return json({ error: "Missing ELEVEN_API_KEY env var" }, 500, request);
      }

      // voice/model (env default, allow override if you want)
      const voiceId = (input.voiceId && String(input.voiceId).trim()) || env.ELEVENLABS_VOICE_ID;
      const modelId = (input.modelId && String(input.modelId).trim()) || env.ELEVENLABS_MODEL_ID || "eleven_multilingual_v2";

      if (!voiceId) {
        return json({ error: "Missing ELEVEN_VOICE_ID env var (or pass voiceId)" }, 500, request);
      }

      const text = input.text.trim();
      const emotion = typeof input.emotion === "string" ? input.emotion : "Neutral";
      const speed = Number.isFinite(Number(input.speed)) ? Number(input.speed) : 1.0;

      // ElevenLabs voice settings
      const stability = emotionToStability(emotion);
      const similarityBoost =
        Number.isFinite(Number(input.similarityBoost)) ? Number(input.similarityBoost) :
        (Number.isFinite(Number(env.ELEVEN_SIMILARITY_BOOST)) ? Number(env.ELEVEN_SIMILARITY_BOOST) : 0.85);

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
        // Try to read error body as text/json
        let errText = "";
        try {
          errText = await res.text();
        } catch {}
        console.warn(`⚠️ ElevenLabs HTTP ${res.status}: ${errText.slice(0, 300)}`);
        return json(
          { error: "ElevenLabs error", status: res.status, details: errText || "(no body)" },
          502,
          request
        );
      }

      // ✅ Return MP3 bytes
      const mp3 = await res.arrayBuffer();

      // (Optional) if you want pitch/speed to be client-side only,
      // keep returning raw mp3 and set AudioSource.pitch = speed in Unity.
      // We still return speed as header for debugging.
      return new Response(mp3, {
        status: 200,
        headers: {
          "Content-Type": "audio/mpeg",
          "Cache-Control": "no-store",
          ...corsHeaders(request),
          "X-Yuna-Emotion": String(emotion),
          "X-Yuna-Speed": String(speed),
        },
      });
    }

    // -----------------------------
    // ✅ /chat  (YOUR ORIGINAL GEMINI)
    // -----------------------------

    // ---- Parse input ----
    const input = await request.json().catch(() => null);
    if (!input || typeof input.message !== "string" || input.message.trim().length === 0) {
      return json(
        { error: "Bad request. Expected JSON: { message: string, history?: [...] }" },
        400,
        request
      );
    }

    const userMessage = input.message.trim();
    const history = Array.isArray(input.history) ? input.history : [];

    // ---- Env checks ----
    if (!env.GEMINI_API_KEY) {
      return json({ error: "Missing GEMINI_API_KEY env var" }, 500, request);
    }

    // IMPORTANT: Use a model that exists & supports generateContent JSON schema mode
    // Default to gemini-2.5-flash (can override via env.GEMINI_MODEL)
    const model = env.GEMINI_MODEL || "gemini-2.5-flash";

    const endpoint =
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(env.GEMINI_API_KEY)}`;

    const systemPrompt = buildSystemPrompt();

    // ---- Gemini request with Structured Output ----
    const schema = buildYunaSchema(); // OBJECT schema for {text,action,emotion,speed}
    const maxAttempts = 2;

    let parsed = null;
    let lastRaw = "";

    for (let attempt = 1; attempt <= maxAttempts; attempt++) {
      const payload = {
        system_instruction: {
          parts: [{ text: systemPrompt }],
        },
        contents: [
          ...historyToGemini(history),
          { role: "user", parts: [{ text: userMessage }] },
        ],
        generationConfig: {
          // Force JSON output
          responseMimeType: "application/json",
          responseSchema: schema,

          temperature: 0.8,
          topP: 0.9,
          maxOutputTokens: 220,
        },
      };

      const res = await fetch(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });

      const data = await res.json().catch(() => null);

      if (!res.ok || !data) {
        const errText = data ? JSON.stringify(data) : "(no json)";
        console.warn(`⚠️ Gemini HTTP error ${res.status} ${errText}`);
        lastRaw = errText;
        continue;
      }

      // Gemini returns candidates[0].content.parts[].text
      const text = extractGeminiText(data);
      lastRaw = text;

      // ⚠️ When responseMimeType is application/json,
      // Gemini often returns the JSON as a STRING in the "text" field.
      // So we parse:
      // 1) parse outer if it's a string containing JSON
      // 2) parse again if needed
      let obj = safeParseJson(text);

      // If the model returned a JSON-string (e.g. "\"{...}\"" or "\"[...]\"")
      if (typeof obj === "string") {
        obj = safeParseJson(obj);
      }

      if (obj && isValidYunaResponse(obj)) {
        parsed = normalize(obj);
        break;
      }

      console.warn(`⚠️ Gemini returned non-matching JSON. rawText: ${String(text).slice(0, 200)}`);

      if (attempt < maxAttempts) {
        // Add a corrective message into history for next attempt
        history.push({
          role: "user",
          content: "Return ONLY valid JSON matching the schema. No extra text.",
        });
      }
    }

    if (!parsed) {
      // Fallback: always return valid schema
      parsed = {
        text: fallbackText(userMessage),
        action: "OnlyTalk",
        emotion: "Neutral",
        speed: 1.0,
      };

      // (optional) debug: expose lastRaw only in dev
      if (env.DEBUG === "1") {
        parsed._debug_raw = lastRaw; // remove this in prod if you want strict keys only
      }
    }

    // If you want STRICT no extra keys in response, ensure we don’t leak _debug_raw:
    if (parsed._debug_raw) delete parsed._debug_raw;

    return json(parsed, 200, request);
  },
};

// ---------------- Helpers ----------------

function buildSystemPrompt() {
  return `
You are Yuna, an AI friend.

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
- "text" is what Yuna says to the user.
- If user asks for an action you cannot do, choose "OnlyTalk".
- Keep "text" concise and natural.
`;
}

function buildYunaSchema() {
  return {
    type: "OBJECT",
    properties: {
      text: { type: "STRING", minLength: 1 },
      action: {
        type: "STRING",
        enum: ["Dance", "Turn", "Wave", "Jump", "Clap", "Kiss", "OnlyTalk"],
      },
      emotion: {
        type: "STRING",
        enum: ["Happy", "Neutral", "Sad", "Excited", "Calm"],
      },
      speed: { type: "NUMBER", minimum: 0.9, maximum: 1.1 },
    },
    required: ["text", "action", "emotion", "speed"],
    propertyOrdering: ["text", "action", "emotion", "speed"],
  };
}

function historyToGemini(history) {
  const slice = history.slice(-10);
  return slice
    .filter(
      (m) =>
        m &&
        (m.role === "user" || m.role === "assistant") &&
        typeof m.content === "string"
    )
    .map((m) => ({
      role: m.role === "assistant" ? "model" : "user",
      parts: [{ text: m.content }],
    }));
}

function extractGeminiText(data) {
  const parts = data?.candidates?.[0]?.content?.parts;
  if (!Array.isArray(parts)) return "";
  const t = parts.map((p) => p?.text || "").join("");
  return String(t).trim();
}

function safeParseJson(text) {
  if (text == null) return null;
  let s = String(text).trim();

  // Remove code fences if any
  s = s.replace(/^```json\s*/i, "");
  s = s.replace(/^```\s*/i, "");
  s = s.replace(/```$/i, "").trim();

  // Extract first JSON-looking block if extra text exists
  const firstBrace = s.indexOf("{");
  const lastBrace = s.lastIndexOf("}");
  const firstBracket = s.indexOf("[");
  const lastBracket = s.lastIndexOf("]");

  // Prefer object if present, otherwise array
  if (firstBrace !== -1 && lastBrace !== -1 && lastBrace > firstBrace) {
    s = s.slice(firstBrace, lastBrace + 1);
  } else if (firstBracket !== -1 && lastBracket !== -1 && lastBracket > firstBracket) {
    s = s.slice(firstBracket, lastBracket + 1);
  }

  try {
    return JSON.parse(s);
  } catch {
    return null;
  }
}

function isValidYunaResponse(obj) {
  const actions = ["Dance", "Turn", "Wave", "Jump", "Clap", "Kiss", "OnlyTalk"];
  const emotions = ["Happy", "Neutral", "Sad", "Excited", "Calm"];

  if (!obj || typeof obj !== "object" || Array.isArray(obj)) return false;

  if (typeof obj.text !== "string" || obj.text.trim().length < 1) return false;
  if (typeof obj.action !== "string" || !actions.includes(obj.action)) return false;
  if (typeof obj.emotion !== "string" || !emotions.includes(obj.emotion)) return false;

  const sp = Number(obj.speed);
  if (!Number.isFinite(sp)) return false;
  if (sp < 0.9 || sp > 1.1) return false;

  // Strict keys only
  const keys = Object.keys(obj).sort();
  const required = ["action", "emotion", "speed", "text"].sort();
  if (keys.length !== required.length) return false;
  for (let i = 0; i < required.length; i++) {
    if (keys[i] !== required[i]) return false;
  }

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

function clamp(n, a, b) {
  return Math.max(a, Math.min(b, n));
}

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
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      ...corsHeaders(request),
    },
  });
}

// ---------------- ElevenLabs helpers ----------------

function emotionToStability(emotion) {
  // Stability: düşük = daha ekspresif / canlı
  //            yüksek = daha stabil / sakin / monoton
  switch (String(emotion || "Neutral")) {

    case "Happy":
      // Smile / StarEye
      return 0.35;

    case "Joy":
      // Daha coşkulu Happy
      return 0.30;

    case "Excited":
      // En enerjik durum
      return 0.22;

    case "Flirty":
      // Heart Eye, hafif yumuşak ama canlı
      return 0.40;

    case "Cute":
      // Blush, yumuşak ama monoton değil
      return 0.45;

    case "Pouty":
      // Pout, biraz duygu var ama abartı yok
      return 0.50;

    case "Sad":
      // Düşük enerji, daha stabil
      return 0.65;

    case "Angry":
      // Kontrollü ama sert ton
      return 0.42;

    case "Confused":
      // Kararsız, hafif dalgalı
      return 0.48;

    case "Surprised":
      // Anlık vurgu, ama çok kaotik olmasın
      return 0.28;

    case "Calm":
      // Yumuşak, güven veren
      return 0.55;

    case "Neutral":
    default:
      return 0.50;
  }
}


const ipHits = new Map();

function getClientIp(request) {
  return (
    request.headers.get("CF-Connecting-IP") ||
    request.headers.get("X-Forwarded-For")?.split(",")[0] ||
    "unknown"
  );
}

function isRateLimitedSafe(request) {
  try {
    const ip = getClientIp(request);
    const now = Date.now();

    const entry = ipHits.get(ip) || { count: 0, ts: now };

    if (now - entry.ts > 60_000) {
      entry.count = 1;
      entry.ts = now;
    } else {
      entry.count++;
    }

    ipHits.set(ip, entry);

    // 🔥 hard cap: map temizliği
    if (ipHits.size > 1000) ipHits.clear();

    return entry.count > 20;
  } catch (e) {
    // rate limit patlarsa request’i KESME
    return false;
  }
}

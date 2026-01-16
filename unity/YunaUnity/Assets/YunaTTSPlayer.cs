using UnityEngine;
using UnityEngine.Networking;
using System.Collections;
using System.Text;

public class YunaTTSPlayer : MonoBehaviour
{
    [Header("Backend")]
    public string workerTtsUrl = "https://yuna-api.example.workers.dev/tts";
    public string appAuthToken = "<APP_AUTH_TOKEN>";

    [Header("Audio")]
    public AudioSource audioSource;

    // iOS->Unity köprüsü için: Swift tarafı UnitySendMessage ile bunu çağıracak
    // Swift: UnitySendMessage("YunaBridge", "SpeakFromiOS", "{\"text\":\"..\",\"emotion\":\"..\",\"speed\":1.0}")
    public void SpeakFromiOS(string json)
    {
        Debug.Log($"[YunaTTS] ✅ SpeakFromiOS called. json len={ (json == null ? 0 : json.Length) } json={json}");

        if (string.IsNullOrEmpty(json))
        {
            Debug.LogError("[YunaTTS] ❌ SpeakFromiOS json empty");
            return;
        }

        SpeakPayload payload = null;
        try
        {
            payload = JsonUtility.FromJson<SpeakPayload>(json);
        }
        catch (System.Exception e)
        {
            Debug.LogError("[YunaTTS] ❌ JSON parse exception: " + e.Message);
            return;
        }

        if (payload == null)
        {
            Debug.LogError("[YunaTTS] ❌ payload null after parse");
            return;
        }

        Debug.Log($"[YunaTTS] Parsed -> text='{payload.text}' emotion='{payload.emotion}' speed={payload.speed}");

        Speak(payload.text, payload.emotion, payload.speed);
    }

    [System.Serializable]
    private class SpeakPayload
    {
        public string text;
        public string emotion;
        public float speed = 1f;
    }

    private void Awake()
    {
        if (!audioSource) audioSource = GetComponent<AudioSource>();
        Debug.Log($"[YunaTTS] Awake. audioSource={(audioSource ? "OK" : "NULL")} obj='{gameObject.name}'");
    }

    private void Start()
    {
        Debug.Log($"[YunaTTS] Start. workerTtsUrl={workerTtsUrl}");
    }

    public void Speak(string text, string emotion = "Neutral", float speed = 1f)
    {
        Debug.Log($"[YunaTTS] ▶️ Speak() called. textLen={(text == null ? 0 : text.Length)} emotion={emotion} speed={speed}");

        if (!audioSource) audioSource = GetComponent<AudioSource>();
        if (!audioSource)
        {
            Debug.LogError("[YunaTTS] ❌ AudioSource missing (no component).");
            return;
        }

        if (string.IsNullOrEmpty(workerTtsUrl))
        {
            Debug.LogError("[YunaTTS] ❌ workerTtsUrl empty");
            return;
        }

        if (string.IsNullOrEmpty(appAuthToken))
        {
            Debug.LogError("[YunaTTS] ❌ appAuthToken empty");
            return;
        }

        if (string.IsNullOrWhiteSpace(text))
        {
            Debug.LogWarning("[YunaTTS] ⚠️ Speak called with empty text");
            return;
        }

        StopAllCoroutines(); // üst üste binmesin (istersen kaldır)
        StartCoroutine(SpeakCoroutine(text, emotion, speed));
    }

    IEnumerator SpeakCoroutine(string text, string emotion, float speed)
    {
        Debug.Log("[YunaTTS] 🌐 SpeakCoroutine start");

        var payload = "{\"text\":" + JsonEscape(text) +
                      ",\"emotion\":\"" + EscapePlain(emotion) + "\"" +
                      ",\"speed\":" + speed.ToString("0.###") + "}";

        Debug.Log($"[YunaTTS] Request payload: {payload}");

        using (var req = new UnityWebRequest(workerTtsUrl, "POST"))
        {
            req.uploadHandler = new UploadHandlerRaw(Encoding.UTF8.GetBytes(payload));
            req.downloadHandler = new DownloadHandlerAudioClip(workerTtsUrl, AudioType.MPEG);

            req.SetRequestHeader("Content-Type", "application/json");
            req.SetRequestHeader("Authorization", "Bearer " + appAuthToken);
            req.SetRequestHeader("Accept", "audio/mpeg");

            var startTime = Time.realtimeSinceStartup;
            yield return req.SendWebRequest();
            var dt = Time.realtimeSinceStartup - startTime;

            Debug.Log($"[YunaTTS] Response: result={req.result} code={req.responseCode} time={dt:0.000}s err={req.error}");

            if (req.result != UnityWebRequest.Result.Success || req.responseCode >= 400)
            {
                // ❗️DownloadHandlerAudioClip bazen text body'yi vermez; raw data okumaya çalışalım
                string errBody = "";
                try
                {
                    var data = req.downloadHandler != null ? req.downloadHandler.data : null;
                    if (data != null && data.Length > 0)
                        errBody = Encoding.UTF8.GetString(data);
                }
                catch { }

                Debug.LogError($"[YunaTTS] ❌ HTTP {req.responseCode} {req.error}\nBody: {errBody}");
                yield break;
            }

            AudioClip clip = null;
            try
            {
                clip = DownloadHandlerAudioClip.GetContent(req);
            }
            catch (System.Exception e)
            {
                Debug.LogError("[YunaTTS] ❌ AudioClip parse exception: " + e.Message);
                yield break;
            }

            if (!clip)
            {
                Debug.LogError("[YunaTTS] ❌ clip null");
                yield break;
            }

            Debug.Log($"[YunaTTS] ✅ clip ok. length={clip.length:0.00}s freq={clip.frequency} channels={clip.channels} samples={clip.samples}");

            audioSource.pitch = Mathf.Clamp(speed, 0.5f, 2.0f);
            audioSource.clip = clip;

            Debug.Log($"[YunaTTS] 🔊 Play() now. pitch={audioSource.pitch} volume={audioSource.volume} mute={audioSource.mute}");
            audioSource.Play();

            // Play gerçekten başladı mı kontrol
            yield return null;
            Debug.Log($"[YunaTTS] isPlaying={audioSource.isPlaying}");
        }
    }

    static string EscapePlain(string s)
    {
        if (string.IsNullOrEmpty(s)) return "";
        return s.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\n", "\\n");
    }

    static string JsonEscape(string s)
    {
        if (s == null) s = "";
        return "\"" + s.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\n", "\\n") + "\"";
    }
}
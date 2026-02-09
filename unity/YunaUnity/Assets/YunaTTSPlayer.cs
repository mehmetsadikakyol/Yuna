using UnityEngine;
using UnityEngine.Networking;
using System.Collections;
using System.Text;
using System.Runtime.InteropServices;

public class YunaTTSPlayer : MonoBehaviour
{
#if UNITY_IOS && !UNITY_EDITOR
    [DllImport("__Internal")]
    private static extern void YunaUnityTTSFinished();
#endif

    [Header("Backend")]
    // cloudflare
    //public string workerTtsUrl = "https://yuna-api.example.workers.dev/tts";
    // AWS
    public string workerTtsUrl = "https://yuna-api.coreapps.co/tts-elevenlabs";
    public string appAuthToken = "<APP_AUTH_TOKEN>";

    [Header("Voice")]
    public string voiceId = "tnSpp4vdxKPjI9w0GnoV"; // Inspector'dan değiştirilecek

    [Header("Audio")]
    public AudioSource audioSource;

    // --- Latency helpers ---
    [Header("Perf / Latency")]
    [Tooltip("Çok küçük cevaplarda bile decode tamamlanmadan Play çağrısı gelebilir. 0 bırakabilirsin.")]
    public int preloadAudioDataTimeoutMs = 250;

    private Coroutine speakRoutine;
    private Coroutine waitRoutine;
    private bool isBargeInStopped = false;

    // iOS->Unity köprüsü için: Swift tarafı UnitySendMessage ile bunu çağıracak
    // Swift: UnitySendMessage("YunaUnityBridge", "SpeakFromiOS", "{\"text\":\"..\",\"emotion\":\"..\",\"speed\":1.0}")
    public void SpeakFromiOS(string json)
    {
        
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

       
        Speak(payload.text, payload.action, payload.emotion, payload.speed, payload.userId);
    }

    [System.Serializable]
    private class SpeakPayload
    {
        public string text;
        public string emotion;
        public float speed = 1f;
        public string action;

        public string userId; // ✅ NEW
    }

    private void Awake()
    {
        if (!audioSource) audioSource = GetComponent<AudioSource>();
    }

    public void Speak(string text, string action, string emotion = "Neutral", float speed = 1f, string userId = null)
    {
        if (!audioSource) audioSource = GetComponent<AudioSource>();
        if (!audioSource)
        {
            Debug.LogError("[YunaTTS] ❌ AudioSource missing (no component).");
            return;
        }

        if (string.IsNullOrWhiteSpace(text))
        {
            Debug.LogWarning("[YunaTTS] ⚠️ Speak called with empty text");
            return;
        }

        // yeni konuşma başlıyorsa barge-in stop reset
        isBargeInStopped = false;

        // sadece kendi coroutine’lerini durdur
        if (speakRoutine != null) StopCoroutine(speakRoutine);
        if (waitRoutine != null) StopCoroutine(waitRoutine);

        speakRoutine = StartCoroutine(SpeakCoroutine(text, action, emotion, speed, userId));    
    }

    IEnumerator SpeakCoroutine(string text, string action, string emotion, float speed, string userId)
    {
        var payload =
        "{\"userId\":\"" + EscapePlain(userId) + "\"" +      // ✅ NEW
        ",\"text\":" + JsonEscape(text) +
        ",\"emotion\":\"" + EscapePlain(emotion) + "\"" +
        ",\"speed\":" + speed.ToString("0.###") +
        ",\"voiceId\":\"" + EscapePlain(voiceId) + "\"" +
        "}";

        using (var req = new UnityWebRequest(workerTtsUrl, "POST"))
        {
            // ✅ Upload raw JSON
            req.uploadHandler = new UploadHandlerRaw(Encoding.UTF8.GetBytes(payload));

            // ✅ Download MP3 -> AudioClip
            // Streaming worker yaptık ama Unity tarafında DownloadHandlerAudioClip yine
            // "tam dosyayı" aldıktan sonra clip üretir (Unity native streaming decode yok).
            // Yine de worker tarafındaki streaming: edge buffering azalır, TTFB düşebilir.
            req.downloadHandler = new DownloadHandlerAudioClip(workerTtsUrl, AudioType.MPEG);
            //req.downloadHandler = new DownloadHandlerAudioClip(workerTtsUrl, AudioType.WAV);

            // ✅ Perf flags (küçük ama ücretsiz kazanımlar)
            req.disposeUploadHandlerOnDispose = true;
            req.disposeDownloadHandlerOnDispose = true;

            // ✅ HTTP keep-alive default (Unity) ama header set edebiliriz.
            req.SetRequestHeader("Content-Type", "application/json");
            req.SetRequestHeader("Authorization", "Bearer " + appAuthToken);
            req.SetRequestHeader("Accept", "audio/mpeg");
            //req.SetRequestHeader("Accept", "audio/wav");
           
            // (Opsiyonel) Unity 2021+ destekliyorsa: chunked/streaming transferlerde daha stabil
            // req.chunkedTransfer = true; // bazı platformlarda etkisiz / deprecated olabilir.

            var startTime = Time.realtimeSinceStartup;
            yield return req.SendWebRequest();
            var dt = Time.realtimeSinceStartup - startTime;
            // Debug istersen:
            // Debug.Log($"[YunaTTS] ⏱ TTS download time: {dt:0.000}s");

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

            // ✅ Decode / load audio data ASAP
            // Bazı platformlarda clip “hazır” dönse bile PCM data yüklemesi asenkron olabiliyor.
            // PreloadAudioData, Play() ilk frame’de gecikiyorsa azaltır.
            // (Streaming gibi değil, sadece "ilk play" jitter’ını azaltır.)
            clip.LoadAudioData();

            // (Opsiyonel) Çok kısa bir süre clip'in data’sı hazır olmasını bekle (yükleme sürüyorsa)
            if (preloadAudioDataTimeoutMs > 0)
            {
                float t0 = Time.realtimeSinceStartup;
                float timeout = preloadAudioDataTimeoutMs / 1000f;

                // Unity’de loadState enum: Unloaded/Loading/Loaded/Failed
                while (clip.loadState == AudioDataLoadState.Loading && (Time.realtimeSinceStartup - t0) < timeout)
                    yield return null;
            }

            audioSource.pitch = Mathf.Clamp(speed, 0.5f, 2.0f);
            audioSource.clip = clip;

            // ✅ Play immediately
            audioSource.Play();

            var anim = FindObjectOfType<AnimationPlayer>();
            if (anim != null)
            {
                if (action == "Dance")
                {
                    anim.PlayRandomDance();
                }
                else if (action == "Wave")
                {
                    anim.PlayRandomWave();
                }
                else if (action == "Kiss")
                {
                    anim.PlayRandomKiss();
                }
                else
                {
                    anim.PlayRandomTalk();
                }

                
            }

            if (waitRoutine != null) StopCoroutine(waitRoutine);
                waitRoutine = StartCoroutine(WaitAudioEndThenNotify());
        }
    }

    

    public void StopTTSForBargeIn()
    {
        // Tek yönlü stop: bir kez durdu mu, bu konuşma bitti say
        if (isBargeInStopped) return;
        isBargeInStopped = true;

        // coroutines durdur
        if (speakRoutine != null)
        {
            StopCoroutine(speakRoutine);
            speakRoutine = null;
        }
        if (waitRoutine != null)
        {
            StopCoroutine(waitRoutine);
            waitRoutine = null;
        }

        // audio stop + cleanup
        if (audioSource)
        {
            if (audioSource.isPlaying) audioSource.Stop();
            audioSource.clip = null;
        }

        // anim/face reset
        var anim = FindObjectOfType<AnimationPlayer>();
        if (anim != null)
        {
            anim.PlayRandomIdleIfTalking();

            var faceEx = FindObjectOfType<YunaFaceExpressions>();
            if (faceEx != null) faceEx.ClearExpression();
        }

        Debug.Log("[YunaTTS] ✅ STOP for barge-in (one-way)");
    }


    private IEnumerator WaitAudioEndThenNotify()
    {
        // Play çağrısı bu frame’de isPlaying true olmayabilir → 1 frame bekle
        yield return null;

        // ✅ Daha doğru bitiş: timeSamples/length bazen daha stabil ama logic değiştirmeyelim.
        yield return new WaitWhile(() => audioSource != null && audioSource.isPlaying);

#if UNITY_IOS && !UNITY_EDITOR
        YunaUnityTTSFinished();
#endif

        var anim = FindObjectOfType<AnimationPlayer>();
        if (anim != null)
        {
            anim.PlayRandomIdleIfTalking();

            
            var faceEx = FindObjectOfType<YunaFaceExpressions>();
            if (faceEx != null)
            {
                faceEx.ClearExpression();
            }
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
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
    public string workerTtsUrl = "https://yuna-api.coreapps.co/tts";
    public string appAuthToken = "<APP_AUTH_TOKEN>";

    [Header("Audio")]
    public AudioSource audioSource;

    [Header("Gender")]
    public bool female = true;

    [Header("Perf / Latency")]
    [Tooltip("Çok küçük cevaplarda bile decode tamamlanmadan Play çağrısı gelebilir. 0 bırakabilirsin.")]
    public int preloadAudioDataTimeoutMs = 250;

    private Coroutine speakRoutine;
    private Coroutine waitRoutine;
    private bool isBargeInStopped = false;

    // iOS->Unity köprüsü için: Swift tarafı UnitySendMessage ile bunu çağıracak
    // Swift: UnitySendMessage("YunaUnityBridge", "SpeakFromiOS", "{\"text\":\"..\",\"emotion\":\"..\",\"speed\":1.0,\"language\":\"tr\"}")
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

        Speak(payload.text, payload.action, payload.emotion, payload.speed, payload.userId, payload.language);
    }

    [System.Serializable]
    private class SpeakPayload
    {
        public string text;
        public string emotion;
        public float speed = 1f;
        public string action;
        public string userId;
        public string language;
    }

    private void Awake()
    {
        if (!audioSource) audioSource = GetComponent<AudioSource>();
    }

    public void Speak(string text, string action, string emotion = "Neutral", float speed = 1f, string userId = null, string language = "en")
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

        isBargeInStopped = false;

        if (speakRoutine != null) StopCoroutine(speakRoutine);
        if (waitRoutine != null) StopCoroutine(waitRoutine);

        speakRoutine = StartCoroutine(SpeakCoroutine(text, action, emotion, speed, userId, language));
    }

    IEnumerator SpeakCoroutine(string text, string action, string emotion, float speed, string userId, string language)
    {
        // Dile göre her iki provider için voiceId seç
        string voiceIdElevenLabs, voiceIdCartesia;

        if (female)
        {
            voiceIdElevenLabs = "tnSpp4vdxKPjI9w0GnoV";
            switch (language)
            {
                case "tr":
                    voiceIdCartesia   = "fa7bfcdc-603c-4bf1-a600-a371400d2f8c"; // leyla
                    break;
                case "en":
                    voiceIdCartesia   = "e07c00bc-4134-4eae-9ea4-1a55fb45746b"; // brooke
                    break;
                case "es":
                    voiceIdCartesia   = "CARTESIA_ES_VOICE_ID";
                    break;
                case "pt":
                    voiceIdCartesia   = "CARTESIA_PT_VOICE_ID";
                    break;
                case "de":
                    voiceIdCartesia   = "CARTESIA_DE_VOICE_ID";
                    break;
                case "fr":
                    voiceIdCartesia   = "CARTESIA_FR_VOICE_ID";
                    break;
                case "it":
                    voiceIdCartesia   = "CARTESIA_IT_VOICE_ID";
                    break;
                case "ru":
                    voiceIdCartesia   = "CARTESIA_RU_VOICE_ID";
                    break;
                case "zh":
                    voiceIdCartesia   = "CARTESIA_ZH_VOICE_ID";
                    break;
                case "ja":
                    voiceIdCartesia   = "CARTESIA_JA_VOICE_ID";
                    break;
                case "ko":
                    voiceIdCartesia   = "CARTESIA_KO_VOICE_ID";
                    break;
                case "ar":
                    voiceIdCartesia   = "CARTESIA_AR_VOICE_ID";
                    break;
                case "nl":
                    voiceIdCartesia   = "CARTESIA_NL_VOICE_ID";
                    break;
                case "sv":
                    voiceIdCartesia   = "CARTESIA_SV_VOICE_ID";
                    break;
                case "nb":
                    voiceIdCartesia   = "CARTESIA_NO_VOICE_ID";
                    break;
                case "fi":
                    voiceIdCartesia   = "CARTESIA_FI_VOICE_ID";
                    break;
                default:
                    voiceIdCartesia   = "e07c00bc-4134-4eae-9ea4-1a55fb45746b"; // brooke
                    break;
            }
        }
        else 
        {
            voiceIdElevenLabs = "UgBBYS2sOqTuMpoF3BR0";
            switch (language)
            {
                case "tr":
                    voiceIdCartesia   = "39f753ef-b0eb-41cd-aa53-2f3c284f948f"; // emre
                    break;
                case "en":
                    voiceIdCartesia   = "47c38ca4-5f35-497b-b1a3-415245fb35e1"; // daniel
                    break;
                case "es":
                    voiceIdCartesia   = "CARTESIA_ES_VOICE_ID";
                    break;
                case "pt":
                    voiceIdCartesia   = "CARTESIA_PT_VOICE_ID";
                    break;
                case "de":
                    voiceIdCartesia   = "CARTESIA_DE_VOICE_ID";
                    break;
                case "fr":
                    voiceIdCartesia   = "CARTESIA_FR_VOICE_ID";
                    break;
                case "it":
                    voiceIdCartesia   = "CARTESIA_IT_VOICE_ID";
                    break;
                case "ru":
                    voiceIdCartesia   = "CARTESIA_RU_VOICE_ID";
                    break;
                case "zh":
                    voiceIdCartesia   = "CARTESIA_ZH_VOICE_ID";
                    break;
                case "ja":
                    voiceIdCartesia   = "CARTESIA_JA_VOICE_ID";
                    break;
                case "ko":
                    voiceIdCartesia   = "CARTESIA_KO_VOICE_ID";
                    break;
                case "ar":
                    voiceIdCartesia   = "CARTESIA_AR_VOICE_ID";
                    break;
                case "nl":
                    voiceIdCartesia   = "CARTESIA_NL_VOICE_ID";
                    break;
                case "sv":
                    voiceIdCartesia   = "CARTESIA_SV_VOICE_ID";
                    break;
                case "nb":
                    voiceIdCartesia   = "CARTESIA_NO_VOICE_ID";
                    break;
                case "fi":
                    voiceIdCartesia   = "CARTESIA_FI_VOICE_ID";
                    break;
                default:
                    voiceIdCartesia   = "47c38ca4-5f35-497b-b1a3-415245fb35e1"; // daniel
                    break;
            }
        }

        var payload =
            "{\"userId\":\""           + EscapePlain(userId)           + "\"" +
            ",\"text\":"               + JsonEscape(text)               +
            ",\"emotion\":\""          + EscapePlain(emotion)           + "\"" +
            ",\"speed\":"              + speed.ToString("0.###")        +
            ",\"language\":\""         + EscapePlain(language)          + "\"" +
            ",\"voiceIdElevenLabs\":\"" + EscapePlain(voiceIdElevenLabs) + "\"" +
            ",\"voiceIdCartesia\":\""   + EscapePlain(voiceIdCartesia)   + "\"" +
            "}";

        using (var req = new UnityWebRequest(workerTtsUrl, "POST"))
        {
            req.uploadHandler   = new UploadHandlerRaw(Encoding.UTF8.GetBytes(payload));
            req.downloadHandler = new DownloadHandlerAudioClip(workerTtsUrl, AudioType.MPEG);

            req.disposeUploadHandlerOnDispose   = true;
            req.disposeDownloadHandlerOnDispose = true;

            req.SetRequestHeader("Content-Type",  "application/json");
            req.SetRequestHeader("Authorization", "Bearer " + appAuthToken);
            req.SetRequestHeader("Accept",        "audio/mpeg");

            var startTime = Time.realtimeSinceStartup;
            yield return req.SendWebRequest();
            var dt = Time.realtimeSinceStartup - startTime;
            // Debug.Log($"[YunaTTS] ⏱ TTS download time: {dt:0.000}s");

            if (req.result != UnityWebRequest.Result.Success || req.responseCode >= 400)
            {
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

            clip.LoadAudioData();

            if (preloadAudioDataTimeoutMs > 0)
            {
                float t0      = Time.realtimeSinceStartup;
                float timeout = preloadAudioDataTimeoutMs / 1000f;

                while (clip.loadState == AudioDataLoadState.Loading && (Time.realtimeSinceStartup - t0) < timeout)
                    yield return null;
            }

            audioSource.pitch = Mathf.Clamp(speed, 0.5f, 2.0f);
            audioSource.clip  = clip;
            audioSource.Play();

            var anim = FindObjectOfType<AnimationPlayer>();
            if (anim != null)
            {
                if (action == "Dance")       anim.PlayRandomDance();
                else if (action == "Wave")   anim.PlayRandomWave();
                else if (action == "Kiss")   anim.PlayRandomKiss();
                else                         anim.PlayRandomTalk();
            }

            if (waitRoutine != null) StopCoroutine(waitRoutine);
            waitRoutine = StartCoroutine(WaitAudioEndThenNotify());
        }
    }

    public void StopTTSForBargeIn()
    {
        if (isBargeInStopped) return;
        isBargeInStopped = true;

        if (speakRoutine != null) { StopCoroutine(speakRoutine); speakRoutine = null; }
        if (waitRoutine  != null) { StopCoroutine(waitRoutine);  waitRoutine  = null; }

        if (audioSource)
        {
            if (audioSource.isPlaying) audioSource.Stop();
            audioSource.clip = null;
        }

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
        yield return null;
        yield return new WaitWhile(() => audioSource != null && audioSource.isPlaying);

#if UNITY_IOS && !UNITY_EDITOR
        YunaUnityTTSFinished();
#endif

        var anim = FindObjectOfType<AnimationPlayer>();
        if (anim != null)
        {
            anim.PlayRandomIdleIfTalking();
            var faceEx = FindObjectOfType<YunaFaceExpressions>();
            if (faceEx != null) faceEx.ClearExpression();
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

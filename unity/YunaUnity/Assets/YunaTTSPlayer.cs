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
        string voiceIdElevenLabs, voiceIdCartesia, voiceIdInworld;



        if (female)
        {
            voiceIdElevenLabs = "tnSpp4vdxKPjI9w0GnoV";
            switch (language)
            {
                case "en":
                    voiceIdCartesia   = "e07c00bc-4134-4eae-9ea4-1a55fb45746b"; // brooke
                    voiceIdInworld = "Sarah";
                    break;
                case "es":
                    voiceIdCartesia   = "ccfea4bf-b3f4-421e-87ed-dd05dae01431"; // alondra
                    voiceIdInworld = "Lupita";
                    break;
                case "pt":
                    voiceIdCartesia   = "d4b44b9a-82bc-4b65-b456-763fce4c52f9"; // beatriz
                    voiceIdInworld = "Maitê";
                    break;
                case "de":
                    voiceIdCartesia   = "b9de4a89-2257-424b-94c2-db18ba68c81a"; // viktoria
                    voiceIdInworld = "Johanna";
                    break;
                case "fr":
                    voiceIdCartesia   = "187d1cc5-a771-4ccd-9110-9df8c4e39499"; // mika
                    voiceIdInworld = "Hélène";
                    break;
                case "it":
                    voiceIdCartesia   = "d718e944-b313-4998-b011-d1cc078d4ef3"; // liv
                    voiceIdInworld = "Orietta";
                    break;
                case "ru":
                    voiceIdCartesia   = "642014de-c0e3-4133-adc0-36b5309c23e6"; // irina
                    voiceIdInworld = "Elena";
                    break;
                case "zh":
                    voiceIdCartesia   = "7a5d4663-88ae-47b7-808e-8f9b9ee4127b"; // hua
                    voiceIdInworld = "Jing";
                    break;
                case "ja":
                    voiceIdCartesia   = "2b568345-1d48-4047-b25f-7baccf842eb0"; // yumiko
                    voiceIdInworld = "Asuka";
                    break;
                case "ko":
                    voiceIdCartesia   = "304fdbd8-65e6-40d6-ab78-f9d18b9efdf9"; // jihyun
                    voiceIdInworld = "Minji";
                    break;
                case "ar":
                    voiceIdCartesia   = "002622d8-19d0-4567-a16a-f99c7397c062"; // huda
                    voiceIdInworld = "Nour";
                    break;
                case "nl":
                    voiceIdCartesia   = "225ba8cf-9fc2-4371-a78c-fe38ba38898a"; // anneliese
                    voiceIdInworld = "Lore";
                    break;
                default:
                    voiceIdCartesia   = "e07c00bc-4134-4eae-9ea4-1a55fb45746b"; // brooke
                    voiceIdInworld = "Sarah";
                    break;
            }
        }
        else
        {
            voiceIdElevenLabs = "UgBBYS2sOqTuMpoF3BR0";
            switch (language)
            {
                case "en":
                    voiceIdCartesia   = "47c38ca4-5f35-497b-b1a3-415245fb35e1"; // daniel
                    voiceIdInworld = "Mark";
                    break;
                case "es":
                    voiceIdCartesia   = "79743797-2087-422f-8dc7-86f9efca85f1"; // fran
                    voiceIdInworld = "Miguel";
                    break;
                case "pt":
                    voiceIdCartesia   = "6a360542-a117-4ed5-9e09-e8bf9b05eabb"; // tiago
                    voiceIdInworld = "Heitor";
                    break;
                case "de":
                    voiceIdCartesia   = "b7187e84-fe22-4344-ba4a-bc013fcb533e"; // sebastian
                    voiceIdInworld = "Josef";
                    break;
                case "fr":
                    voiceIdCartesia   = "ab636c8b-9960-4fb3-bb0c-b7b655fb9745"; // erwan
                    voiceIdInworld = "Étienne";
                    break;
                case "it":
                    voiceIdCartesia   = "e5923af7-a329-4e9b-b95a-5ace4a083535"; // lucio
                    voiceIdInworld = "Gianni";
                    break;
                case "ru":
                    voiceIdCartesia   = "888b7df4-e165-4852-bfec-0ab2b96aaa46"; // dmitri
                    voiceIdInworld = "Nikolai";
                    break;
                case "zh":
                    voiceIdCartesia   = "16212f18-4955-4be9-a6cd-2196ce2c11d1"; // hao
                    voiceIdInworld = "Yichen";
                    break;
                case "ja":
                    voiceIdCartesia   = "e8a863c6-22c7-4671-86ca-91cacffc038d"; // daisuke
                    voiceIdInworld = "Satoshi";
                    break;
                case "ko":
                    voiceIdCartesia   = "af6beeea-d732-40b6-8292-73af0035b740"; // byungtae
                    voiceIdInworld = "Seojun";
                    break;
                case "ar":
                    voiceIdCartesia   = "664aec8a-64a4-4437-8a0b-a61aa4f51fe6"; // hassan
                    voiceIdInworld = "Omar";
                    break;
                case "nl":
                    voiceIdCartesia   = "4b250449-c635-4b63-bd1d-b654b12ffcd4"; // jeroen
                    voiceIdInworld = "Lennart";
                    break;
                default:
                    voiceIdCartesia   = "47c38ca4-5f35-497b-b1a3-415245fb35e1"; // daniel
                    voiceIdInworld = "Mark";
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
            ",\"voiceIdInworld\":\""    + EscapePlain(voiceIdInworld)    + "\"" +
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

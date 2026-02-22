using UnityEngine;

public class YunaUnityBridge : MonoBehaviour
{
    public static YunaUnityBridge Instance;

    [Header("Refs")]
    public YunaTTSPlayer tts;   // 👈 Inspector’dan bağlanacak

    [Header("FaceAnimator")]
    public YunaFaceExpressions faceAnimator;

    void Awake()
    {
        if (Instance != null && Instance != this)
        {
            Destroy(gameObject);
            return;
        }
        Instance = this;
    }

    public void BindAvatar(GameObject avatarRoot)
    {
        if (avatarRoot == null) return;

        tts = avatarRoot.GetComponentInChildren<YunaTTSPlayer>(true);
        faceAnimator = avatarRoot.GetComponentInChildren<YunaFaceExpressions>(true);
                    
        Debug.Log($"[YunaUnityBridge] Bound avatar. tts={(tts ? tts.name : "NULL")} face={(faceAnimator ? faceAnimator.name : "NULL")}");
    }

    public void StopTTSForBargeIn(string _)
    {
        if (!tts)
        {
            Debug.LogError("[YunaUnityBridge] ❌ TTS reference missing!");
            return;
        }

        tts.StopTTSForBargeIn();
    }
    
    public void SpeakFromiOS(string json)
    {
        var data = JsonUtility.FromJson<SpeakPayload>(json);
        if (data == null)
        {
            Debug.LogError("[YunaUnityBridge] JSON parse failed");
            return;
        }

        if (!tts)
        {
            Debug.LogError("[YunaUnityBridge] ❌ TTS reference missing!");
            return;
        }

        // ✅ Debug: iOS’tan userId geliyor mu?
        if (string.IsNullOrWhiteSpace(data.userId))
        {
            Debug.LogError("[YunaUnityBridge] ❌ userId EMPTY in SpeakFromiOS payload! json=" + json);
            return; // (istersen return etme, ama backend 400 alırsın)
        }

        if (faceAnimator)
        {
            faceAnimator.PlayExpressionByName(data.emotion);
        }
        else
        {
            Debug.LogError("[YunaTTS] faceAnimator is NULL");
        }

        // ✅ userId’yi TTS’ye geçir
        tts.Speak(data.text, data.action, data.emotion, data.speed, data.userId, data.language);
    }

    [System.Serializable]
    private class SpeakPayload
    {
        public string text;
        public string emotion;
        public float speed;
        public string action;

        public string userId; // ✅ NEW
        public string language;
    }
}
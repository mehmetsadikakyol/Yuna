using UnityEngine;

public class YunaUnityBridge : MonoBehaviour
{
    public static YunaUnityBridge Instance;

    [Header("Refs")]
    public YunaTTSPlayer tts;   // 👈 Inspector’dan bağlanacak

    void Awake()
    {
        Instance = this;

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

        tts.Speak(data.text, data.emotion, data.speed);
    }

    [System.Serializable]
    private class SpeakPayload
    {
        public string text;
        public string emotion;
        public float speed;
    }
}
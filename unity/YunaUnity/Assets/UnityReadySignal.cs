using System.Runtime.InteropServices;
using UnityEngine;

public class UnityReadySignal : MonoBehaviour
{
#if UNITY_IOS && !UNITY_EDITOR
    [DllImport("__Internal")]
    private static extern void YunaUnityReady();
#endif

    private void Start()
    {
        // İlk frame'de çalışır -> sahne yüklenmiş olur.
#if UNITY_IOS && !UNITY_EDITOR
        YunaUnityReady();
#endif
    }
}
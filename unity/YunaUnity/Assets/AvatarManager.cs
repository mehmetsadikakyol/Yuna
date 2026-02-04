using UnityEngine;
using UnityEngine.AddressableAssets;
using UnityEngine.ResourceManagement.AsyncOperations;
using System.Collections;

public class AvatarManager : MonoBehaviour
{
    [SerializeField] private Transform spawnPoint;

    private GameObject currentAvatar;
    private AsyncOperationHandle<GameObject>? currentHandle;

    private void Start()
    {
        LoadAvatar("yuna_c1"); // default avatar
    }

    // iOS'tan UnitySendMessage ile çağrılacak
    public void LoadAvatar(string avatarId)
    {
        StartCoroutine(LoadRoutine(avatarId));
    }

    private IEnumerator LoadRoutine(string avatarId)
    {
        string key = $"avatar_{avatarId}";

        // 1) Eski avatarı sil
        if (currentAvatar != null)
        {
            Destroy(currentAvatar);
            currentAvatar = null;
        }

        // 2) Eski handle'ı bırak (RAM temizliği için kritik)
        if (currentHandle.HasValue)
        {
            Addressables.Release(currentHandle.Value);
            currentHandle = null;
        }

        // 3) iOS için bellek temizliği (fark ettirir)
        yield return Resources.UnloadUnusedAssets();
        System.GC.Collect();

        // 4) Yeni avatar prefabını load et
        var handle = Addressables.LoadAssetAsync<GameObject>(key);
        currentHandle = handle;

        yield return handle;

        if (handle.Status != AsyncOperationStatus.Succeeded || handle.Result == null)
        {
            Debug.LogError("Avatar load failed: " + key);
            yield break;
        }

        // 5) Spawn et
        currentAvatar = Instantiate(handle.Result, spawnPoint.position, spawnPoint.rotation, spawnPoint);

        // Bridge'e bildir
        var bridge = FindObjectOfType<YunaUnityBridge>();
        if (bridge != null)
        {
            bridge.BindAvatar(currentAvatar);
        }
        else
        {
            Debug.LogError("YunaUnityBridge not found in scene!");
        }


    }
}
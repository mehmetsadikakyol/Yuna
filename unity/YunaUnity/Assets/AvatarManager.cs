using UnityEngine;
using UnityEngine.AddressableAssets;
using UnityEngine.ResourceManagement.AsyncOperations;
using System.Collections;
using System.Runtime.InteropServices;

public class AvatarManager : MonoBehaviour
{
#if UNITY_IOS && !UNITY_EDITOR
    [DllImport("__Internal")]
    private static extern void YunaUnityReady();
#endif


    [SerializeField] private Transform spawnPoint;
    [SerializeField] private Transform roomSpawnPoint;

    private GameObject currentAvatar;
    private GameObject currentRoom;
    private AsyncOperationHandle<GameObject>? currentHandle;
    private AsyncOperationHandle<GameObject>? currentHandleRoom;

    private void Start()
    {
        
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
        if (currentRoom != null)
        {
            Destroy(currentRoom);
            currentRoom = null;
        }

        

        // 2) Eski handle'ı bırak (RAM temizliği için kritik)
        if (currentHandle.HasValue)
        {
            Addressables.Release(currentHandle.Value);
            currentHandle = null;
        }
        if (currentHandleRoom.HasValue)
        {
            Addressables.Release(currentHandleRoom.Value);
            currentHandleRoom = null;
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

        var camPivot = FindObjectOfType<CameraPivotFollowXZ>();
        if (camPivot != null)
        {
            camPivot.BindAvatar(currentAvatar);
        }
        else
        {
            Debug.LogError("CameraPivotFollowXZ not found in scene!");
        }

        string[] rooms = { "Room_A", "Room_B", "Room_C", "Room_D" };

        string keyRoom = rooms[UnityEngine.Random.Range(0, rooms.Length)];

        var handleRoom = Addressables.LoadAssetAsync<GameObject>(keyRoom);
        currentHandleRoom = handleRoom;

        yield return handleRoom;

        if (handleRoom.Status != AsyncOperationStatus.Succeeded || handleRoom.Result == null)
        {
            Debug.LogError("Room load failed: " + keyRoom);
            yield break;
        }

        // 5) Spawn et
        currentRoom = Instantiate(handleRoom.Result, roomSpawnPoint.position, roomSpawnPoint.rotation, roomSpawnPoint);



        // İlk frame'de çalışır -> sahne yüklenmiş olur.
#if UNITY_IOS && !UNITY_EDITOR
        YunaUnityReady();
#endif
        


    }
}
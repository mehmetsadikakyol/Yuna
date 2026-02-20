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
  

    private GameObject currentAvatar;
    private AsyncOperationHandle<GameObject>? currentHandle;
  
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


        yield return null; // iOS için güvenli frame

        Renderer[] renderers = currentAvatar.GetComponentsInChildren<Renderer>(true);

        foreach (Renderer r in renderers)
        {
            Material[] mats = r.materials;

            for (int i = 0; i < mats.Length; i++)
            {
                if (mats[i].HasProperty("_ShadowStrength"))
                    mats[i].SetFloat("_ShadowStrength", 0.5f);

                //if (mats[i].HasProperty("_ShadowReceive"))
                  //  mats[i].SetFloat("_ShadowReceive", 0f);

                //if (mats[i].HasProperty("_UseShadow"))
                  //  mats[i].SetInt("_UseShadow", 0);
            }

            r.materials = mats;
        }


        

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

      

        GameObject roomA = GameObject.Find("Room_A");
        if(roomA != null)
        {
            OpenCubeBackdrop backdrop = roomA.GetComponent<OpenCubeBackdrop>();
            if(backdrop != null)
            {
                // Örnek: coroutine çağır
                yield return StartCoroutine(backdrop.LoadMaterialsFromStreamingAssets(keyRoom));
            }
        }
        else
        {
            Debug.LogError("Room_A bulunamadı!");
        }


        // İlk frame'de çalışır -> sahne yüklenmiş olur.
#if UNITY_IOS && !UNITY_EDITOR
        YunaUnityReady();
#endif
        


    }
}
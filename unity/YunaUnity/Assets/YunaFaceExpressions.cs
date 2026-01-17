using System;
using System.Collections.Generic;
using UnityEngine;

public class YunaFaceExpressions : MonoBehaviour
{
    [Header("Renderer")]
    public SkinnedMeshRenderer faceRenderer;

    [Header("Smoothing")]
    public float blendInSpeed = 10f;
    public float blendOutSpeed = 7f;
    [Range(0f, 1f)] public float masterIntensity = 1f;

    [Header("Apply Timing")]
    [Tooltip("TRUE: LateUpdate'te uygula (başkaları Update'te yazıyorsa ezmek için)")]
    public bool applyInLateUpdate = true;

    [Header("Debug")]
    public bool debugLogs = true;
    [Tooltip("Sadece şu shape için frame-sonu kontrol logu basar")]
    public string debugWatchShape = "mouthSmileLeft";

    private float expressionAlpha = 0f;
    private ExpressionPreset currentPreset = null;

    private readonly Dictionary<string, int> shapeIndex = new Dictionary<string, int>(StringComparer.Ordinal);
    private readonly Dictionary<int, float> baseWeightSnap = new Dictionary<int, float>();
    private readonly Dictionary<int, float> targetWeights = new Dictionary<int, float>();

    [Serializable]
    public class ShapeWeight
    {
        public string shapeName;
        [Range(0f, 100f)] public float weight;
    }

    [Serializable]
    public class ExpressionPreset
    {
        public string name;
        public List<ShapeWeight> shapes = new List<ShapeWeight>();
    }

    [Header("Presets")]
    public ExpressionPreset SmilePreset = new ExpressionPreset
    {
        name = "Smile",
        shapes = new List<ShapeWeight>
        {
            new ShapeWeight{ shapeName = "mouthSmileLeft",  weight = 90f },
            new ShapeWeight{ shapeName = "mouthSmileRight", weight = 90f },
            new ShapeWeight{ shapeName = "mouthDimpleRight",weight = 30f },
            new ShapeWeight{ shapeName = "mouthStretchLeft",weight = 30f },
            new ShapeWeight{ shapeName = "eyeBlinkLeft",    weight = 10f },
            new ShapeWeight{ shapeName = "eyeBlinkRight",   weight = 10f },
        }
    };

    void Awake()
    {
        if (!faceRenderer)
            faceRenderer = GetComponentInChildren<SkinnedMeshRenderer>();

        if (debugLogs)
        {
            Debug.Log($"[YunaFaceExpressions] Awake on GO='{gameObject.name}'. faceRenderer={(faceRenderer ? faceRenderer.name : "NULL")}");
            if (faceRenderer)
            {
                Debug.Log($"[YunaFaceExpressions] sharedMesh='{faceRenderer.sharedMesh?.name}'");
            }
        }

        BuildIndexCache();
        SnapshotBaseWeights();
    }

    void BuildIndexCache()
    {
        shapeIndex.Clear();

        if (!faceRenderer || !faceRenderer.sharedMesh)
        {
            Debug.LogError("[YunaFaceExpressions] faceRenderer/sharedMesh missing");
            return;
        }

        var mesh = faceRenderer.sharedMesh;
        int count = mesh.blendShapeCount;

        if (debugLogs) Debug.Log($"[YunaFaceExpressions] Mesh='{mesh.name}', blendShapeCount={count}");

        for (int i = 0; i < count; i++)
        {
            string n = mesh.GetBlendShapeName(i);
            if (!shapeIndex.ContainsKey(n))
                shapeIndex.Add(n, i);
        }

        if (debugLogs) Debug.Log($"[YunaFaceExpressions] BuildIndexCache done. indexed={shapeIndex.Count}");
    }

    void SnapshotBaseWeights()
    {
        baseWeightSnap.Clear();
        if (!faceRenderer || !faceRenderer.sharedMesh) return;

        int count = faceRenderer.sharedMesh.blendShapeCount;
        for (int i = 0; i < count; i++)
            baseWeightSnap[i] = faceRenderer.GetBlendShapeWeight(i);

        if (debugLogs) Debug.Log($"[YunaFaceExpressions] SnapshotBaseWeights done. captured={count}");
    }

    void Update()
    {
        // sadece alpha hesapla; applyInLateUpdate ise ağırlıkları burada uygulamayacağız
        bool hasPreset = currentPreset != null;
        float targetAlpha = hasPreset ? 1f : 0f;
        float speed = hasPreset ? blendInSpeed : blendOutSpeed;
        expressionAlpha = Mathf.MoveTowards(expressionAlpha, targetAlpha, speed * Time.deltaTime);

        if (!applyInLateUpdate)
            ApplyWeights("Update");
    }

    void LateUpdate()
    {
        if (applyInLateUpdate)
            ApplyWeights("LateUpdate");

        // Frame sonunda gerçekten kaçta kaldı? (overwrite var mı net gösterir)
        if (debugLogs && faceRenderer && !string.IsNullOrEmpty(debugWatchShape) && shapeIndex.TryGetValue(debugWatchShape, out var idx))
        {
            float now = faceRenderer.GetBlendShapeWeight(idx);
            Debug.Log($"[YunaFaceExpressions] END-OF-FRAME watch '{debugWatchShape}' = {now:0.##}");
        }
    }

    void ApplyWeights(string phase)
    {
        if (!faceRenderer) return;

        if (currentPreset == null && expressionAlpha <= 0.0001f)
            return;

        targetWeights.Clear();
        if (currentPreset != null)
        {
            foreach (var sw in currentPreset.shapes)
            {
                if (string.IsNullOrEmpty(sw.shapeName)) continue;
                if (!shapeIndex.TryGetValue(sw.shapeName, out int idx))
                {
                    if (debugLogs) Debug.LogWarning($"[YunaFaceExpressions] shape not found: {sw.shapeName}");
                    continue;
                }
                targetWeights[idx] = sw.weight;
            }
        }

        if (debugLogs)
            Debug.Log($"[YunaFaceExpressions] {phase}: preset={(currentPreset?.name ?? "NULL")} alpha={expressionAlpha:0.00} targets={targetWeights.Count}");

        foreach (var kv in targetWeights)
        {
            int idx = kv.Key;
            float presetW = kv.Value * masterIntensity;

            // base’i her frame okumak: (anim/ulipsync vs) üzerine eklemek için
            float baseNow = faceRenderer.GetBlendShapeWeight(idx);

            float finalW = Mathf.Clamp(baseNow + (presetW * expressionAlpha), 0f, 100f);
            faceRenderer.SetBlendShapeWeight(idx, finalW);

            if (debugLogs && currentPreset != null && currentPreset.name == "Smile")
            {
                // çok spam olmasın diye sadece 1-2 shape loglamak istersen burada kısıtlayabilirsin
                // Debug.Log($"SET idx={idx} baseNow={baseNow:0.##} preset={presetW:0.##} final={finalW:0.##}");
            }
        }
    }

    // --- Public API ---
    public void PlaySmile()
    {
        Debug.Log("[YunaFaceExpressions] ✅ PlaySmile()");
        currentPreset = SmilePreset;
        SnapshotBaseWeights();
    }

    public void ClearExpression()
    {
        Debug.Log("[YunaFaceExpressions] ✅ ClearExpression()");
        currentPreset = null;
    }


}
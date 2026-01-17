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

    [Range(0f, 1f)]
    public float masterIntensity = 1f;

    private float expressionAlpha = 0f;
    private ExpressionPreset currentPreset = null;

    private readonly Dictionary<string, int> shapeIndex = new Dictionary<string, int>(StringComparer.Ordinal);
    private readonly Dictionary<int, float> baseWeight = new Dictionary<int, float>();
    private readonly Dictionary<int, float> targetWeights = new Dictionary<int, float>();

    [Header("Debug")]
    public bool debugLogs = true;
    [Tooltip("Kaç frame'de bir Update debug yazsın")]
    public int debugEveryNFrames = 30;

    private int _frame;
    private bool _didPrintMeshListOnce = false;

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
            new ShapeWeight{ shapeName = "eyeBlinkLeft",    weight = 10f },
            new ShapeWeight{ shapeName = "eyeBlinkRight",   weight = 10f },
        }
    };

    void Awake()
    {
        if (!faceRenderer) faceRenderer = GetComponentInChildren<SkinnedMeshRenderer>();

        if (debugLogs)
        {
            Debug.Log($"[YunaFaceExpressions] Awake on GO='{gameObject.name}'. faceRenderer={(faceRenderer ? faceRenderer.name : "NULL")}");
            if (faceRenderer && faceRenderer.sharedMesh)
                Debug.Log($"[YunaFaceExpressions] Mesh='{faceRenderer.sharedMesh.name}', blendShapeCount={faceRenderer.sharedMesh.blendShapeCount}");
        }

        BuildIndexCache();
        SnapshotBaseWeights();

        // İstersen en başta bir kere mesh isimlerini bas:
        PrintAllBlendShapeNamesOnce();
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

        for (int i = 0; i < count; i++)
        {
            string n = mesh.GetBlendShapeName(i);
            if (!shapeIndex.ContainsKey(n))
                shapeIndex.Add(n, i);
        }

        if (debugLogs)
            Debug.Log($"[YunaFaceExpressions] BuildIndexCache done. indexed={shapeIndex.Count}");
    }

    void SnapshotBaseWeights()
    {
        baseWeight.Clear();
        if (!faceRenderer || !faceRenderer.sharedMesh) return;

        int count = faceRenderer.sharedMesh.blendShapeCount;
        for (int i = 0; i < count; i++)
        {
            baseWeight[i] = faceRenderer.GetBlendShapeWeight(i);
        }

        if (debugLogs)
            Debug.Log($"[YunaFaceExpressions] SnapshotBaseWeights done. captured={baseWeight.Count}");
    }

    void PrintAllBlendShapeNamesOnce()
    {
        if (!debugLogs) return;
        if (_didPrintMeshListOnce) return;
        _didPrintMeshListOnce = true;

        if (!faceRenderer || !faceRenderer.sharedMesh)
        {
            Debug.LogWarning("[YunaFaceExpressions] PrintAllBlendShapeNamesOnce: faceRenderer/sharedMesh missing");
            return;
        }

        var mesh = faceRenderer.sharedMesh;
        int count = mesh.blendShapeCount;

        // Çok uzun olabilir. İlk 80 taneyi basalım.
        int max = Mathf.Min(count, 80);
        Debug.Log($"[YunaFaceExpressions] BlendShape names (first {max}/{count}):");
        for (int i = 0; i < max; i++)
        {
            Debug.Log($"  [{i}] {mesh.GetBlendShapeName(i)}");
        }
    }

    void Update()
    {
        if (!faceRenderer || !faceRenderer.sharedMesh) return;

        _frame++;

        bool hasPreset = currentPreset != null;
        float targetAlpha = hasPreset ? 1f : 0f;
        float speed = hasPreset ? blendInSpeed : blendOutSpeed;
        expressionAlpha = Mathf.MoveTowards(expressionAlpha, targetAlpha, speed * Time.deltaTime);

        if (debugLogs && (_frame % debugEveryNFrames == 0))
        {
            Debug.Log($"[YunaFaceExpressions] Update: preset={(hasPreset ? currentPreset.name : "NULL")} alpha={expressionAlpha:0.###} intensity={masterIntensity:0.##}");
        }

        if (expressionAlpha <= 0.0001f && !hasPreset) return;

        targetWeights.Clear();

        if (currentPreset != null)
        {
            foreach (var sw in currentPreset.shapes)
            {
                if (string.IsNullOrEmpty(sw.shapeName)) continue;

                if (!shapeIndex.TryGetValue(sw.shapeName, out int idx))
                {
                    if (debugLogs)
                        Debug.LogWarning($"[YunaFaceExpressions] ❌ Shape NOT FOUND in mesh: '{sw.shapeName}' (check exact name!)");
                    continue;
                }

                targetWeights[idx] = sw.weight;
            }
        }

        if (debugLogs && (_frame % debugEveryNFrames == 0))
        {
            Debug.Log($"[YunaFaceExpressions] targetWeights count={targetWeights.Count}");
        }

        // Eğer count=0 ise zaten hiçbir şey set edilmiyor demek.
        foreach (var kv in targetWeights)
        {
            int idx = kv.Key;
            float presetW = kv.Value * masterIntensity;

            // DEBUG: baseW’yi iki şekilde görelim
            float baseW_now = faceRenderer.GetBlendShapeWeight(idx);
            float baseW_snap = baseWeight.TryGetValue(idx, out var bw) ? bw : baseW_now;

            // Şu an sen “additive” istiyorsun, ama baseW_now kullanınca,
            // biz kendimizin yazdığı ağırlığı tekrar okuyabiliyoruz.
            // Sorunu ayıklamak için: baseW'yi snapshot'tan kullanalım (daha stabil)
            float baseW = baseW_snap;

            float finalW = Mathf.Clamp(baseW + (presetW * expressionAlpha), 0f, 100f);

            faceRenderer.SetBlendShapeWeight(idx, finalW);

            if (debugLogs && (_frame % debugEveryNFrames == 0))
            {
                string n = faceRenderer.sharedMesh.GetBlendShapeName(idx);
                Debug.Log($"[YunaFaceExpressions] SET '{n}' idx={idx} baseNow={baseW_now:0.##} baseSnap={baseW_snap:0.##} preset={presetW:0.##} final={finalW:0.##}");
            }
        }
    }

    // --- Public API ---

    public void PlaySmile()
    {
        Debug.Log("[YunaFaceExpressions] ✅ PlaySmile()");
        currentPreset = SmilePreset;

        // Sahne/idle base’i aldıktan sonra expression overlay daha stabil olur:
        SnapshotBaseWeights();

        // Hızlı test için alpha’yı bir anda yükseltmek istersen:
        // expressionAlpha = 1f;
    }

    public void ClearExpression()
    {
        Debug.Log("[YunaFaceExpressions] ClearExpression()");
        currentPreset = null;
    }

    public void PlayPreset(ExpressionPreset preset)
    {
        Debug.Log($"[YunaFaceExpressions] PlayPreset: {(preset != null ? preset.name : "NULL")}");
        currentPreset = preset;
        SnapshotBaseWeights();
    }
}
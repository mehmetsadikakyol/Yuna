using System;
using System.Collections.Generic;
using Unity.Collections;
using UnityEngine;
using UnityEngine.Animations;
using UnityEngine.Playables;

public class YunaFaceExpressions : MonoBehaviour
{
    [Header("Refs")]
    public Animator animator;                 // Idle / body animasyonu koşan Animator
    public SkinnedMeshRenderer faceRenderer;  // Blendshape'lerin olduğu SMR

    [Header("Auto Eye Idle - Gaze Tuning")]
    [Range(0.1f, 20f)]
    public float gazeAmount = 1f; // 6-12 genelde iyi

    [Header("Expression Smoothing")]
    public float blendInSpeed = 10f;
    public float blendOutSpeed = 7f;
    [Range(0f, 1f)] public float masterIntensity = 1f;

    [Header("Auto Eye Idle (Only when NO expression)")]
    public bool autoEyeIdleEnabled = true;

    [Tooltip("Blink aralığı (sn)")]
    public Vector2 blinkInterval = new Vector2(2.8f, 5.0f);

    [Tooltip("Göz kapama süresi (sn) (kapan + aç)")]
    public Vector2 blinkDuration = new Vector2(0.14f, 0.22f);

    [Range(0f, 100f)]
    public float blinkMaxWeight = 65f;

    [Tooltip("Bakış hedefi değiştirme aralığı (sn)")]
    public Vector2 gazeChangeInterval = new Vector2(2.0f, 4.5f);

    [Tooltip("Bakış blend hızı")]
    public float gazeLerpSpeed = 2.0f;

    [Range(0f, 100f)]
    public float gazeMaxWeight = 10f;

    [Header("Debug")]
    public bool debugLogs = true;
    public string debugWatchShape = "eyeBlinkLeft";

    // ---------------- Presets ----------------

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

            // Expression göz içeriyorsa kalsın; autoEyeIdle expression sırasında zaten duracak.
            new ShapeWeight{ shapeName = "eyeBlinkLeft",    weight = 10f },
            new ShapeWeight{ shapeName = "eyeBlinkRight",   weight = 10f },
        }
    };
    public ExpressionPreset SadPreset = new ExpressionPreset
    {
        name = "Sad",
        shapes = new List<ShapeWeight>
        {
            // DUMMY — sen bunları gerçek isim/weight ile değiştireceksin
            new ShapeWeight{ shapeName = "mouthPucker", weight = 70f },
            new ShapeWeight{ shapeName = "mouthFrownRight", weight = 100f },
            new ShapeWeight{ shapeName = "mouthFrownLeft", weight = 100f },
            new ShapeWeight{ shapeName = "browInnerUp", weight = 100f },

            // Göz/kaş vs. gerekiyorsa ekle
            new ShapeWeight{ shapeName = "Inori_Blink_R", weight = 10f },
            new ShapeWeight{ shapeName = "Inori_Blink_L", weight = 10f },
        }
    };
    public ExpressionPreset StarEyePreset = new ExpressionPreset
    {
        name = "StarEye",
        shapes = new List<ShapeWeight>
        {
            new ShapeWeight{ shapeName = "星目", weight = 100f },
    
        }
    };
     public ExpressionPreset JoyPreset = new ExpressionPreset
    {
        name = "Joy",
        shapes = new List<ShapeWeight>
        {
            new ShapeWeight{ shapeName = "mouthSmileLeft",  weight = 60f },
            new ShapeWeight{ shapeName = "mouthSmileRight", weight = 60f },
            new ShapeWeight{ shapeName = "cheekSquintLeft",weight = 80f },
            new ShapeWeight{ shapeName = "cheekSquintRight",weight = 80f },
            new ShapeWeight{ shapeName = "eyeBlinkLeft",    weight = 100f },
            new ShapeWeight{ shapeName = "eyeBlinkRight",   weight = 100f },
        }
    };
    public ExpressionPreset AngryPreset = new ExpressionPreset
    {
        name = "Angry",
        shapes = new List<ShapeWeight>
        {
            new ShapeWeight{ shapeName = "mouthFrownRight", weight = 100f },
            new ShapeWeight{ shapeName = "mouthFrownLeft", weight = 100f },
            new ShapeWeight{ shapeName = "browDownLeft", weight = 100f },
            new ShapeWeight{ shapeName = "browDownRight", weight = 100f },
            new ShapeWeight{ shapeName = "noseSneerLeft", weight = 30f },
            new ShapeWeight{ shapeName = "noseSneerRight", weight = 30f },
        }
    };
    public ExpressionPreset ConfusedPreset = new ExpressionPreset
    {
        name = "Confused",
        shapes = new List<ShapeWeight>
        {
            new ShapeWeight{ shapeName = "browInnerUpSurprised", weight = 25f },
            new ShapeWeight{ shapeName = "vrc.v_ou", weight = 90f },
            new ShapeWeight{ shapeName = "はちゅ目", weight = 100f },
        }
    };

    public ExpressionPreset SurprisedPreset = new ExpressionPreset
    {
        name = "Surprised",
        shapes = new List<ShapeWeight>
        {
            new ShapeWeight{ shapeName = "browInnerUpSurprised", weight = 100f },
            new ShapeWeight{ shapeName = "eyeWideLeft", weight = 100f },
            new ShapeWeight{ shapeName = "eyeWideRight", weight = 100f },
            new ShapeWeight{ shapeName = "jawOpen", weight = 20f },
            new ShapeWeight{ shapeName = "mouthStretchLeft",weight = 30f },
            new ShapeWeight{ shapeName = "mouthStretchRight",weight = 30f },
            new ShapeWeight{ shapeName = "vrc.v_oh", weight = 100f },
        }
    };

    public ExpressionPreset HeartEyePreset = new ExpressionPreset
    {
        name = "HeartEye",
        shapes = new List<ShapeWeight>
        {
            new ShapeWeight{ shapeName = "はぁと", weight = 100f },
        }
    };

    public ExpressionPreset BlushPreset = new ExpressionPreset
    {
        name = "Blush",
        shapes = new List<ShapeWeight>
        {
            new ShapeWeight{ shapeName = "照れ1", weight = 100f },
        }
    };


    public ExpressionPreset PoutPreset = new ExpressionPreset
    {
        name = "Pout",
        shapes = new List<ShapeWeight>
        {
            new ShapeWeight{ shapeName = "browDownLeft",  weight = 30f },
            new ShapeWeight{ shapeName = "browDownRight", weight = 30f },
            new ShapeWeight{ shapeName = "cheekPuff",weight = 70f },
            new ShapeWeight{ shapeName = "eyeBlinkLeft",    weight = 15f },
            new ShapeWeight{ shapeName = "eyeBlinkRight",   weight = 15f },
            new ShapeWeight{ shapeName = "mouthFrownRight", weight = 100f },
            new ShapeWeight{ shapeName = "mouthFrownLeft", weight = 100f },
            new ShapeWeight{ shapeName = "mouthPucker", weight = 100f },
            new ShapeWeight{ shapeName = "noseSneerLeft", weight = 50f },
            new ShapeWeight{ shapeName = "noseSneerRight", weight = 50f },
        }
    };

  

    // ---------------- Runtime state ----------------

    private ExpressionPreset currentPreset = null;
    private float expressionAlpha = 0f;

    // blendShapeName -> mesh blendshape index
    private readonly Dictionary<string, int> shapeIndex = new Dictionary<string, int>(StringComparer.Ordinal);

    // expression targets: index -> weight
    private readonly Dictionary<int, float> targetWeights = new Dictionary<int, float>();

    // overlay add buffer (index -> addWeight)
    private float[] addBuffer; // managed buffer
    private int blendShapeCount = 0;

    // --- auto eye state ---
    private bool autoEyeIdleRunning = false;
    private float nextBlinkAt = 0f;
    private float blinkStartAt = -1f;
    private float blinkDur = 0.18f;

    private float nextGazeAt = 0f;
    private Vector2 gazeTarget = Vector2.zero;   // x: horiz (-1..1), y: vert (-1..1)
    private Vector2 gazeCurrent = Vector2.zero;

    // ---------------- Playables (Animator üstüne additive) ----------------

    private PlayableGraph graph;
    private AnimatorControllerPlayable controllerPlayable;
    private AnimationScriptPlayable jobPlayable;
    private AnimationPlayableOutput output;

    private RuntimeAnimatorController cachedController;

    private NativeArray<PropertyStreamHandle> handles; // blendShape.<name> handle list (0..blendShapeCount-1)
    private NativeArray<float> addValues;              // additive weights (0..100) same order

    struct BlendshapeAddJob : IAnimationJob
    {
        public NativeArray<PropertyStreamHandle> handles;
        public NativeArray<float> addValues;

        public void ProcessAnimation(AnimationStream stream)
        {
            for (int i = 0; i < handles.Length; i++)
            {
                var h = handles[i];
                if (!h.IsValid(stream)) continue;

                float baseVal = h.GetFloat(stream);   // Animator/uLipSync ne yazdıysa
                float add = addValues[i];             // bizim additive overlay
                float finalVal = Mathf.Clamp(baseVal + add, 0f, 100f);
                h.SetFloat(stream, finalVal);
            }
        }

        public void ProcessRootMotion(AnimationStream stream) { }
    }

    // ---------------- Unity lifecycle ----------------

    void Awake()
    {
        if (!animator) animator = GetComponent<Animator>();
        if (!faceRenderer) faceRenderer = GetComponentInChildren<SkinnedMeshRenderer>();

        if (!animator || !faceRenderer || !faceRenderer.sharedMesh)
        {
            Debug.LogError("[YunaFaceExpressions] Missing animator/faceRenderer/sharedMesh");
            enabled = false;
            return;
        }

        BuildIndexCache();
        SetupAdditivePlayableGraph();

        // Auto eye idle başlangıç
        ResetAutoEyeIdle(immediate: true);
        autoEyeIdleRunning = true;

        if (debugLogs)
        {
            Debug.Log($"[YunaFaceExpressions] Awake OK. Animator='{animator.name}', faceRenderer='{faceRenderer.name}', blendShapes={blendShapeCount}");
        }
    }

    void OnDisable()
    {
        TeardownPlayableGraph();
    }

    void Update()
    {
        // 1) Expression alpha güncelle
        bool hasPreset = currentPreset != null;
        float targetAlpha = hasPreset ? 1f : 0f;
        float speed = hasPreset ? blendInSpeed : blendOutSpeed;
        expressionAlpha = Mathf.MoveTowards(expressionAlpha, targetAlpha, speed * Time.deltaTime);

        // 2) Auto eye idle: sadece expression yokken çalışsın
        // (expressionAlpha biraz düşerken de durmasını istiyorsun -> "expression is active" = preset var OR alpha > küçük eşik)
        bool expressionActive = (currentPreset != null) || (expressionAlpha > 0.0001f);

        if (autoEyeIdleEnabled)
        {
            TickAutoEyeIdle();
            /*
            if (!expressionActive)
            {
                if (!autoEyeIdleRunning)
                {
                    ResetAutoEyeIdle(immediate: true);
                    autoEyeIdleRunning = true;
                    if (debugLogs) Debug.Log("[YunaFaceExpressions] AutoEye RESUME");
                }
                TickAutoEyeIdle();
            }
            else
            {
                if (autoEyeIdleRunning)
                {
                    autoEyeIdleRunning = false;
                    if (debugLogs) Debug.Log("[YunaFaceExpressions] AutoEye PAUSE (expression active)");
                }
                // expression aktifken auto eye additive = 0'a doğru sönsün istersen:
                gazeCurrent = Vector2.Lerp(gazeCurrent, Vector2.zero, 8f * Time.deltaTime);
                // blink’i de sıfırla
                blinkStartAt = -1f;
            }*/
        }

        // 3) Bu frame için additive overlay buffer'ını hazırla
        BuildAdditiveBuffer();

        // 4) NativeArray'e kopyala (job bunu kullanacak)
        PushAdditiveToJob();

        // Debug watch
        if (debugLogs && !string.IsNullOrEmpty(debugWatchShape) && shapeIndex.TryGetValue(debugWatchShape, out var idx))
        {
            // Burada "final" readback almak zordur (job stream’de).
            // Ama additive değerini göstermek bile yeterli:
            Debug.Log($"[YunaFaceExpressions] add('{debugWatchShape}')={addBuffer[idx]:0.##} preset={(currentPreset?.name ?? "NULL")} alpha={expressionAlpha:0.00}");
        }
    }

    // ---------------- Core: Expression additive ----------------

    void BuildIndexCache()
    {
        shapeIndex.Clear();

        var mesh = faceRenderer.sharedMesh;
        blendShapeCount = mesh.blendShapeCount;
        addBuffer = new float[blendShapeCount];

        for (int i = 0; i < blendShapeCount; i++)
        {
            string n = mesh.GetBlendShapeName(i);
            shapeIndex[n] = i;
        }

        if (debugLogs)
            Debug.Log($"[YunaFaceExpressions] BuildIndexCache done. mesh='{mesh.name}' blendShapeCount={blendShapeCount}");
    }

    void BuildAdditiveBuffer()
    {
        // buffer sıfırla
        Array.Clear(addBuffer, 0, addBuffer.Length);

        // A) Expression preset -> addBuffer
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

            foreach (var kv in targetWeights)
            {
                int idx = kv.Key;
                float presetW = kv.Value * masterIntensity;          // 0..100
                float add = presetW * expressionAlpha;               // alpha ile yumuşat
                addBuffer[idx] += add;
            }
        }

        // B) Auto eye idle -> addBuffer (sadece currentPreset yokken Update’te üretip buraya yansıttık)
        //if (autoEyeIdleEnabled && autoEyeIdleRunning && currentPreset == null && expressionAlpha <= 0.0001f)
        //{
            // Blink (ARKit: eyeBlinkLeft/Right)
            AddIfExists("eyeBlinkLeft",  GetBlinkWeight());
            AddIfExists("eyeBlinkRight", GetBlinkWeight());

            // Gaze (ARKit look directions)
            ApplyGazeToAddBuffer(gazeCurrent);
        //}
    }

    void AddIfExists(string shape, float add)
    {
        if (add <= 0.0001f) return;
        if (!shapeIndex.TryGetValue(shape, out int idx)) return;
        addBuffer[idx] += add;
    }

    // ---------------- Auto eye idle (blink + subtle gaze) ----------------

    void ResetAutoEyeIdle(bool immediate)
    {
        float now = Time.time;

        nextBlinkAt = now + UnityEngine.Random.Range(blinkInterval.x, blinkInterval.y);
        blinkStartAt = -1f;
        blinkDur = UnityEngine.Random.Range(blinkDuration.x, blinkDuration.y);

        nextGazeAt = now + UnityEngine.Random.Range(gazeChangeInterval.x, gazeChangeInterval.y);
        gazeTarget = Vector2.zero;
        if (immediate) gazeCurrent = Vector2.zero;
    }

    void TickAutoEyeIdle()
    {
        float now = Time.time;

        // --- Blink schedule ---
        if (blinkStartAt < 0f && now >= nextBlinkAt)
        {
            blinkStartAt = now;
            blinkDur = UnityEngine.Random.Range(blinkDuration.x, blinkDuration.y);
            nextBlinkAt = now + UnityEngine.Random.Range(blinkInterval.x, blinkInterval.y);

            if (debugLogs) Debug.Log($"[YunaFaceExpressions] AutoBlink START dur={blinkDur:0.###}");
        }

        // --- Gaze schedule ---
        if (now >= nextGazeAt)
        {
            nextGazeAt = now + UnityEngine.Random.Range(gazeChangeInterval.x, gazeChangeInterval.y);

            // çok küçük random bakış (VR için doğal)
            gazeTarget = new Vector2(
                UnityEngine.Random.Range(-1f, 1f),
                UnityEngine.Random.Range(-0.6f, 0.6f)
            );

            // yumuşatmak için hedefi biraz küçült
            gazeTarget *= (0.35f * gazeAmount);

            if (debugLogs) Debug.Log($"[YunaFaceExpressions] AutoGaze new target=({gazeTarget.x:0.##},{gazeTarget.y:0.##})");
        }

        gazeCurrent = Vector2.Lerp(gazeCurrent, gazeTarget, gazeLerpSpeed * Time.deltaTime);
    }

    float GetBlinkWeight()
    {
        if (blinkStartAt < 0f) return 0f;

        float t = (Time.time - blinkStartAt) / Mathf.Max(0.0001f, blinkDur);
        if (t >= 1f)
        {
            blinkStartAt = -1f;
            return 0f;
        }

        // 0..1 boyunca kapat-aç: ease in/out
        // ilk yarı kapan, ikinci yarı aç
        if (t < 0.5f)
        {
            float k = t / 0.5f;
            k = EaseInOut(k);
            return blinkMaxWeight * k;
        }
        else
        {
            float k = (t - 0.5f) / 0.5f;
            k = EaseInOut(1f - k);
            return blinkMaxWeight * k;
        }
    }

    void ApplyGazeToAddBuffer(Vector2 gaze01)
    {
        // gaze01: x horiz (-1..1), y vert (-1..1)
        // ARKit shapes: eyeLookUpLeft/Right, eyeLookDownLeft/Right, eyeLookInLeft/Right, eyeLookOutLeft/Right

        float x = Mathf.Clamp(gaze01.x, -1f, 1f);
        float y = Mathf.Clamp(gaze01.y, -1f, 1f);

        float up = Mathf.Max(0f, y) * gazeMaxWeight;
        float down = Mathf.Max(0f, -y) * gazeMaxWeight;

        // Horizontal: "in/out" sağ-sol gözde ters hissedilebilir; ARKit isimleri genelde:
        // Left eye: In = buruna doğru (sağa), Out = dışa (sola)
        // Right eye: In = buruna doğru (sola), Out = dışa (sağa)
        float leftIn = Mathf.Max(0f, x) * gazeMaxWeight;
        float leftOut = Mathf.Max(0f, -x) * gazeMaxWeight;

        float rightOut = Mathf.Max(0f, x) * gazeMaxWeight;
        float rightIn = Mathf.Max(0f, -x) * gazeMaxWeight;

        AddIfExists("eyeLookUpLeft", up);
        AddIfExists("eyeLookUpRight", up);
        AddIfExists("eyeLookDownLeft", down);
        AddIfExists("eyeLookDownRight", down);

        AddIfExists("eyeLookInLeft", leftIn);
        AddIfExists("eyeLookOutLeft", leftOut);

        AddIfExists("eyeLookOutRight", rightOut);
        AddIfExists("eyeLookInRight", rightIn);
    }

    static float EaseInOut(float t)
    {
        // smoothstep
        t = Mathf.Clamp01(t);
        return t * t * (3f - 2f * t);
    }

    // ---------------- Playables glue ----------------

    void SetupAdditivePlayableGraph()
    {
        cachedController = animator.runtimeAnimatorController;
        if (!cachedController)
        {
            Debug.LogError("[YunaFaceExpressions] Animator controller missing!");
            enabled = false;
            return;
        }

        // Animator'ın controller’ı Playables’a taşınacak (çift çalışmayı engelle)
        animator.runtimeAnimatorController = null;

        var mesh = faceRenderer.sharedMesh;

        // handle arrays: her blendshape için bir stream property handle
        handles = new NativeArray<PropertyStreamHandle>(mesh.blendShapeCount, Allocator.Persistent);
        addValues = new NativeArray<float>(mesh.blendShapeCount, Allocator.Persistent);

        for (int i = 0; i < mesh.blendShapeCount; i++)
        {
            string name = mesh.GetBlendShapeName(i);
            // Property path: "blendShape.<Name>"
            handles[i] = animator.BindStreamProperty(faceRenderer.transform, typeof(SkinnedMeshRenderer), "blendShape." + name);
            addValues[i] = 0f;
        }

        graph = PlayableGraph.Create("YunaFaceExpressionsGraph");
        graph.SetTimeUpdateMode(DirectorUpdateMode.GameTime);

        controllerPlayable = AnimatorControllerPlayable.Create(graph, cachedController);

        var job = new BlendshapeAddJob
        {
            handles = handles,
            addValues = addValues
        };

        jobPlayable = AnimationScriptPlayable.Create(graph, job);
        jobPlayable.AddInput(controllerPlayable, 0, 1f);

        output = AnimationPlayableOutput.Create(graph, "YunaFaceExpressionsOutput", animator);
        output.SetSourcePlayable(jobPlayable);

        graph.Play();

        if (debugLogs)
            Debug.Log("[YunaFaceExpressions] PlayableGraph started. Additive overlay enabled.");
    }

    void PushAdditiveToJob()
    {
        if (!addValues.IsCreated || addBuffer == null) return;

        // addBuffer (managed) -> addValues (native)
        int n = Mathf.Min(addBuffer.Length, addValues.Length);
        for (int i = 0; i < n; i++)
            addValues[i] = addBuffer[i];

        // bazı Unity sürümlerinde job data refresh gerekebilir:
        var job = jobPlayable.GetJobData<BlendshapeAddJob>();
        job.addValues = addValues;
        jobPlayable.SetJobData(job);
    }

    void TeardownPlayableGraph()
    {
        if (graph.IsValid()) graph.Destroy();
        if (handles.IsCreated) handles.Dispose();
        if (addValues.IsCreated) addValues.Dispose();

        // controller'ı geri tak
        if (animator && cachedController && animator.runtimeAnimatorController == null)
            animator.runtimeAnimatorController = cachedController;
    }

    // ---------------- Public API (senin akışın) ----------------

    /// <summary>
    /// Gemini yanıt gelir gelmez: expression’ı başlat. (AutoEye otomatik pause olur)
    /// </summary>
    public void PlaySmile()
    {
        if (debugLogs) Debug.Log("[YunaFaceExpressions] ✅ PlaySmile()");
        currentPreset = SmilePreset;
        // AutoEye pause'u Update içinde otomatik
    }

    /// <summary>
    /// ElevenLabs sesi geldi ve çalmaya başladı anda: expression’ı temizle. (AutoEye otomatik resume olur)
    /// </summary>
    public void ClearExpression()
    {
        if (debugLogs) Debug.Log("[YunaFaceExpressions] ✅ ClearExpression()");
        currentPreset = null;
        // AutoEye resume'u Update içinde otomatik
    }

    /// <summary>
    /// Genel preset oynatmak istersen
    /// </summary>
    public void PlayPreset(ExpressionPreset preset)
    {
        if (debugLogs) Debug.Log($"[YunaFaceExpressions] ✅ PlayPreset({preset?.name ?? "NULL"})");
        currentPreset = preset;
    }

    public void PlaySad()
    {
        if (debugLogs) Debug.Log("[YunaFaceExpressions] ✅ PlaySad()");
        currentPreset = SadPreset;

        // Not: AutoEye pause/resume logic'in Update'te "expressionActive" ile zaten otomatik çalışıyor.
        // Eğer PlaySmile içinde ekstra bir şey yaptıysan (örn. SnapshotBaseWeights gibi),
        // aynı satırı buraya da aynen kopyala.
    }

    public void PlayStarEye()
    {    
        currentPreset = StarEyePreset;
    }

    public void PlayJoy()
    {    
        currentPreset = JoyPreset;
    }

    public void PlayAngry()
    {    
        currentPreset = AngryPreset;
    }

    public void PlayConfused()
    {    
        currentPreset = ConfusedPreset;
    }

    public void PlaySurprised()
    {    
        currentPreset = SurprisedPreset;
    }

    public void PlayHeartEye()
    {    
        currentPreset = HeartEyePreset;
    }

    public void PlayBlush()
    {    
        currentPreset = BlushPreset;
    }

    public void PlayPout()
    {    
        currentPreset = PoutPreset;
    }




    public void PlayExpressionByName(string emotionName)
    {
        if (string.IsNullOrEmpty(emotionName)) return;

        switch (emotionName)
        {
            case "Neutral":
            {
                ClearExpression();
                break;
            }

            case "Happy":
            {
                // %50 Smile / %50 StarEye (istersen oranı değiştirirsin)
                bool pickSmile = UnityEngine.Random.value < 0.5f;

                if (pickSmile) PlaySmile();
                else PlayStarEye();
                break;
            }

            case "Joy":
            {
                // %50 Smile / %50 StarEye (istersen oranı değiştirirsin)
                bool pick = UnityEngine.Random.value < 0.5f;

                if (pick) PlaySmile();
                else PlayJoy();
                break;
            }

            case "Excited":
            {
                // %50 Smile / %50 StarEye (istersen oranı değiştirirsin)
                bool pick = UnityEngine.Random.value < 0.5f;

                if (pick) PlayStarEye();
                else PlayJoy();
                break;
            }

            case "Calm":
            {
                ClearExpression();
                break;
            }

            case "Sad":
                PlaySad();
                break;

            case "Angry":
                PlayAngry();
                break;

            case "Confused":
                PlayConfused();
                break;

            case "Surprised":
                PlaySurprised();
                break;

            case "Flirty":
                PlayHeartEye();
                break;

            case "Cute":
                PlayBlush();
                break;

            case "Pouty":
                PlayPout();
                break;

                

            default:
                if (debugLogs) Debug.LogWarning($"[YunaFaceExpressions] Unknown expression '{emotionName}'");
                break;
        }
    }
}
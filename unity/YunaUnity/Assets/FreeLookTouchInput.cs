using UnityEngine;
using Cinemachine;

/// Cinemachine FreeLook için:
/// - iOS/Android: 
///     * Tek parmak drag = orbit
///     * İki parmak pinch = zoom
/// - Editor: mouse drag ile orbit
/// Not: FreeLook'ta X/Y Input Axis Name boş olmalı.
public class FreeLookTouchInput : MonoBehaviour
{
    [Header("Targets")]
    public CinemachineFreeLook freeLook;

    [Header("Sensitivity")]
    public float xSensitivity = 0.15f;
    public float ySensitivity = 0.12f;
    public bool invertY = false;

    [Header("Limits")]
    public bool clampY = true;
    public float yMin = 0.05f;
    public float yMax = 0.95f;

    [Header("Zoom (Pinch)")]
    public float zoomSpeed = 0.02f;
    public float minZoom = 1.5f;
    public float maxZoom = 6.0f;

    // drag
    private bool dragging;
    private Vector2 lastPos;

    // pinch
    private float lastPinchDist;

    void Reset()
    {
        freeLook = GetComponent<CinemachineFreeLook>();
    }

    void Awake()
    {
        if (!freeLook) freeLook = GetComponent<CinemachineFreeLook>();
        if (!freeLook)
        {
            Debug.LogError("FreeLookTouchInput: CinemachineFreeLook bulunamadı.");
            enabled = false;
            return;
        }

        freeLook.m_XAxis.m_InputAxisName = "";
        freeLook.m_YAxis.m_InputAxisName = "";
    }

    void Update()
    {
#if UNITY_EDITOR
        HandleMouse();
#else
        HandleTouch();
#endif
    }

    // ---------------- Editor (mouse) ----------------

    private void HandleMouse()
    {
        if (Input.GetMouseButtonDown(0))
        {
            dragging = true;
            lastPos = Input.mousePosition;
        }
        else if (Input.GetMouseButtonUp(0))
        {
            dragging = false;
        }

        if (!dragging) return;

        Vector2 cur = Input.mousePosition;
        Vector2 delta = cur - lastPos;
        lastPos = cur;

        ApplyOrbit(delta);
    }

    // ---------------- Mobile (touch) ----------------

    private void HandleTouch()
    {
        if (Input.touchCount == 0)
        {
            dragging = false;
            return;
        }

        // ---------- PINCH (2 parmak) ----------
        if (Input.touchCount == 2)
        {
            Touch t0 = Input.GetTouch(0);
            Touch t1 = Input.GetTouch(1);

            float curDist = Vector2.Distance(t0.position, t1.position);

            if (t0.phase == TouchPhase.Began || t1.phase == TouchPhase.Began)
            {
                lastPinchDist = curDist;
                return;
            }

            float delta = curDist - lastPinchDist;
            lastPinchDist = curDist;

            ApplyZoom(delta);
            return;
        }

        // ---------- ORBIT (1 parmak) ----------
        Touch t = Input.GetTouch(0);

        if (t.phase == TouchPhase.Began)
        {
            dragging = true;
            lastPos = t.position;
        }
        else if (t.phase == TouchPhase.Ended || t.phase == TouchPhase.Canceled)
        {
            dragging = false;
        }

        if (!dragging) return;

        Vector2 deltaPos = t.position - lastPos;
        lastPos = t.position;

        ApplyOrbit(deltaPos);
    }

    // ---------------- Core ----------------

    private void ApplyOrbit(Vector2 delta)
    {
        float dx = delta.x * xSensitivity;
        float dy = delta.y * ySensitivity * (invertY ? 1f : -1f);

        freeLook.m_XAxis.Value += dx;
        freeLook.m_YAxis.Value += dy * 0.0025f;

        if (clampY)
            freeLook.m_YAxis.Value = Mathf.Clamp(freeLook.m_YAxis.Value, yMin, yMax);
    }

    private void ApplyZoom(float pinchDelta)
    {
        // pinchDelta pixel farkı → scale
        float zoomDelta = pinchDelta * zoomSpeed * Time.deltaTime;

        // Orbits birlikte scale edilir
        for (int i = 0; i < 3; i++)
        {
            freeLook.m_Orbits[i].m_Radius -= zoomDelta;
        }

        // Clamp (middle orbit referans)
        float mid = freeLook.m_Orbits[1].m_Radius;
        float clamped = Mathf.Clamp(mid, minZoom, maxZoom);
        float diff = clamped - mid;

        if (Mathf.Abs(diff) > 0.0001f)
        {
            for (int i = 0; i < 3; i++)
                freeLook.m_Orbits[i].m_Radius += diff;
        }
    }
}
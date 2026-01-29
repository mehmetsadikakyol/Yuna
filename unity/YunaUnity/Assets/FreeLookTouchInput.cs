using UnityEngine;
using Cinemachine;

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

    // ✅ NEW: gesture mode tracking
    private bool wasPinchingLastFrame = false;
    private int lastTouchCount = 0;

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

    private void HandleTouch()
    {
        int tc = Input.touchCount;

        // ✅ If all fingers lifted: reset state
        if (tc == 0)
        {
            dragging = false;
            wasPinchingLastFrame = false;
            lastTouchCount = 0;
            return;
        }

        // ✅ Transition handling: if we were pinching and now down to 1 finger,
        // treat this as a fresh drag start to avoid jump.
        if (wasPinchingLastFrame && tc == 1)
        {
            Touch t = Input.GetTouch(0);
            dragging = true;
            lastPos = t.position;          // <-- critical: reset baseline
            wasPinchingLastFrame = false;
            lastTouchCount = tc;
            return;                         // <-- do not orbit this frame
        }

        // ---------- PINCH (2 fingers) ----------
        if (tc >= 2)
        {
            // ✅ If we were dragging and a 2nd finger appears -> finalize drag NOW
            if (!wasPinchingLastFrame)
            {
                dragging = false;           // finalize drag to prevent stale lastPos
            }

            Touch t0 = Input.GetTouch(0);
            Touch t1 = Input.GetTouch(1);

            float curDist = Vector2.Distance(t0.position, t1.position);

            if (t0.phase == TouchPhase.Began || t1.phase == TouchPhase.Began || !wasPinchingLastFrame)
            {
                lastPinchDist = curDist;
                wasPinchingLastFrame = true;
                lastTouchCount = tc;
                return;
            }

            float delta = curDist - lastPinchDist;
            lastPinchDist = curDist;

            ApplyZoom(delta);

            wasPinchingLastFrame = true;
            lastTouchCount = tc;
            return;
        }

        // ---------- ORBIT (1 finger) ----------
        Touch one = Input.GetTouch(0);

        // ✅ If touchcount changed from 0/2+ to 1, re-baseline
        if (lastTouchCount != 1)
        {
            dragging = true;
            lastPos = one.position;
            lastTouchCount = 1;
            return; // avoid jump on the transition frame
        }

        if (one.phase == TouchPhase.Began)
        {
            dragging = true;
            lastPos = one.position;
        }
        else if (one.phase == TouchPhase.Ended || one.phase == TouchPhase.Canceled)
        {
            dragging = false;
        }

        if (!dragging)
        {
            lastTouchCount = 1;
            return;
        }

        Vector2 deltaPos = one.position - lastPos;
        lastPos = one.position;

        ApplyOrbit(deltaPos);

        wasPinchingLastFrame = false;
        lastTouchCount = 1;
    }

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
        float zoomDelta = pinchDelta * zoomSpeed * Time.deltaTime;

        for (int i = 0; i < 3; i++)
        {
            freeLook.m_Orbits[i].m_Radius -= zoomDelta;
        }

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
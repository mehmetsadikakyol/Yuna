using UnityEngine;
using Cinemachine;

public class FreeLookTouchInput : MonoBehaviour
{
    [Header("Targets")]
    public CinemachineFreeLook freeLook;

    [Header("Reference Target (usually avatar root)")]
    public Transform lookTarget;

    [Header("Sensitivity")]
    public float xSensitivity = 0.15f;
    public float ySensitivity = 0.12f;
    public bool invertY = false;


    [Header("Vertical Angle Limit")]
    public float maxVerticalAngle = 10f;

    [Header("Horizontal Angle Limit")]
    public float maxHorizontalAngle = 45f;

    [Header("Zoom (Pinch)")]
    public float zoomSpeed = 0.02f;
    public float minZoom = 5.0f;
    public float maxZoom = 9.0f;

    private bool dragging;
    private Vector2 lastPos;

    private float lastPinchDist;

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

        if (!lookTarget && freeLook.LookAt != null)
            lookTarget = freeLook.LookAt;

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

    // -------------------- ANGLE CHECK --------------------

    private float GetCurrentHorizontalAngle()
    {
        if (!lookTarget) return 0f;

        Vector3 camPos = freeLook.transform.position;
        Vector3 targetPos = new Vector3(0.0f, 2.8f, 0.0f); 

        Vector3 dir = targetPos - camPos;
        dir.y = 0f;

        dir.Normalize();

        float angle = Mathf.Atan2(dir.x, dir.z) * Mathf.Rad2Deg;
        return angle;
    }

    private float GetCurrentVerticalAngle()
    {
        if (!lookTarget) return 0f;

        Vector3 camPos = freeLook.transform.position;
        Vector3 targetPos = new Vector3(0.0f, 2.8f, 0.0f);

        Vector3 dir = targetPos - camPos;

        float horizontalDist = new Vector2(dir.x, dir.z).magnitude;

        float angle = Mathf.Atan2(dir.y, horizontalDist) * Mathf.Rad2Deg;
        return angle;
    }

    // -------------------- MOUSE --------------------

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

    // -------------------- TOUCH --------------------

    private void HandleTouch()
    {
        int tc = Input.touchCount;

        if (tc == 0)
        {
            dragging = false;
            wasPinchingLastFrame = false;
            lastTouchCount = 0;
            return;
        }

        if (wasPinchingLastFrame && tc == 1)
        {
            Touch t = Input.GetTouch(0);
            dragging = true;
            lastPos = t.position;
            wasPinchingLastFrame = false;
            lastTouchCount = tc;
            return;
        }

        // ---------- PINCH ----------
        if (tc >= 2)
        {
            if (!wasPinchingLastFrame)
                dragging = false;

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

        // ---------- ORBIT ----------
        Touch one = Input.GetTouch(0);

        if (lastTouchCount != 1)
        {
            dragging = true;
            lastPos = one.position;
            lastTouchCount = 1;
            return;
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

    // -------------------- ORBIT --------------------

    private void ApplyOrbit(Vector2 delta)
    {
        float dx = delta.x * xSensitivity;
        float dy = delta.y * ySensitivity * (invertY ? 1f : -1f);

        float currentAngle = GetCurrentHorizontalAngle();
        float currentVerticalAngle = GetCurrentVerticalAngle();


        bool allowHorizontal = true;
        bool allowVertical = true;

        if (currentAngle >= maxHorizontalAngle  && dx > 0f)
            allowHorizontal = false;

        if (currentAngle  <= -maxHorizontalAngle  && dx < 0f)
            allowHorizontal = false;

        if (currentVerticalAngle >= maxVerticalAngle && dy < 0f)
            allowVertical = false;

        if (currentVerticalAngle <= -maxVerticalAngle && dy > 0f)
            allowVertical = false;

        if (allowHorizontal)
            freeLook.m_XAxis.Value += dx;

        if (allowVertical)
            freeLook.m_YAxis.Value += dy * 0.0025f;

    }

    // -------------------- ZOOM --------------------

    private void ApplyZoom(float pinchDelta)
    {
        float zoomDelta = pinchDelta * zoomSpeed * Time.deltaTime;

        for (int i = 0; i < 3; i++)
            freeLook.m_Orbits[i].m_Radius -= zoomDelta;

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
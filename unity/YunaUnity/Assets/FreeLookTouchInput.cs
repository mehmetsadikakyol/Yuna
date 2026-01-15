using UnityEngine;
using Cinemachine;

/// Cinemachine FreeLook için:
/// - iOS/Android: tek parmak drag ile orbit
/// - Editor: mouse drag ile orbit
/// Not: FreeLook'ta X/Y Input Axis Name boş olmalı.
public class FreeLookTouchInput : MonoBehaviour
{
    [Header("Targets")]
    public CinemachineFreeLook freeLook;

    [Header("Sensitivity")]
    public float xSensitivity = 0.15f;   // sağ-sol
    public float ySensitivity = 0.12f;   // yukarı-aşağı
    public bool invertY = false;

    [Header("Limits")]
    public bool clampY = true;
    public float yMin = 0.05f;
    public float yMax = 0.95f;

    // drag state
    private bool dragging;
    private Vector2 lastPos;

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

        // Cinemachine'in kendi axis input isimleriyle çakışmasın
        freeLook.m_XAxis.m_InputAxisName = "";
        freeLook.m_YAxis.m_InputAxisName = "";
    }


    void Update()
    {
        if (Input.touchCount > 0)
        {
            var t = Input.GetTouch(0);
            Debug.Log("📱 touchCount=" + Input.touchCount + " phase=" + t.phase + " pos=" + t.position);
        }
        else
        {
            Debug.Log("📱 touchCount=0");
        }

    #if UNITY_EDITOR
        HandleMouse();
    #else
        HandleTouch();
    #endif
    }

    private void HandleMouse()
    {
        // Sol tık basılıyken sürükle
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

        ApplyDelta(delta);
    }

    private void HandleTouch()
    {
        if (Input.touchCount == 0)
        {
            dragging = false;
            return;
        }

        // Tek parmak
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

        Vector2 delta = t.position - lastPos;
        lastPos = t.position;

        ApplyDelta(delta);
    }

    private void ApplyDelta(Vector2 delta)
    {
        // delta pixel; frame-rate bağımsız yapmak için Time.deltaTime ile çarp
        float dx = delta.x * xSensitivity;
        float dy = delta.y * ySensitivity * (invertY ? 1f : -1f);

        // X: degrees (0-360) gibi davranır, value eklemek yeter
        freeLook.m_XAxis.Value += dx;

        // Y: 0..1 arası
        freeLook.m_YAxis.Value += dy * 0.0025f; // Y biraz daha küçük ölçek iyi oluyor

        if (clampY)
            freeLook.m_YAxis.Value = Mathf.Clamp(freeLook.m_YAxis.Value, yMin, yMax);
    }
}
using UnityEngine;

[RequireComponent(typeof(MeshRenderer))]
public class BGQuadScaler : MonoBehaviour
{
    public Camera cam;         // Buraya main camera'yı assign edeceğiz
    public float distance = 30f;  // Quad'ın kameradan uzaklığı

    void Start()
    {
        if (!cam)
            cam = Camera.main;

        // Quad'ı kameranın child'ı olarak konumlandır
        if (transform.parent != cam.transform)
        {
            transform.SetParent(cam.transform, worldPositionStays: false);
        }

        // Kameranın tam önüne koy
        transform.localPosition = new Vector3(0, 0, distance);
        transform.localRotation = Quaternion.identity;

        UpdateScale();
    }

    void Update()
    {
        // Aspect değişirse (fullscreen değişimi vs.) güncelle
        UpdateScale();
    }

    void UpdateScale()
    {
        if (!cam) return;

        float fovRad = cam.fieldOfView * Mathf.Deg2Rad;
        float height = 2f * distance * Mathf.Tan(fovRad * 0.5f);
        float width  = height * cam.aspect;

        transform.localScale = new Vector3(width, height, 1f);
    }
}

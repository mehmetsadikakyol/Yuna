using UnityEngine;

[DefaultExecutionOrder(10000)]
public class HeadRotationOffset : MonoBehaviour
{
    [Header("Camera Follow")]
    public Transform targetCamera;
    public bool followCamera = true;

    [Header("Manual Offset (Fallback / Additive)")]
    public float yaw = 0f;
    public float pitch = 0f;
    public float roll = 0f;

    [Header("Limits")]
    public float maxYaw = 60f;
    public float maxPitch = 35f;

    [Header("Smoothing")]
    public float smoothSpeed = 8f;

    private Animator animator;
    private Transform head;

    private Quaternion currentOffset = Quaternion.identity;

    void Awake()
    {
        animator = GetComponent<Animator>();

        if (animator == null)
        {
            Debug.LogError("Animator yok!");
            enabled = false;
            return;
        }

        head = animator.GetBoneTransform(HumanBodyBones.Head);

        if (head == null)
        {
            Debug.LogError("Head bone bulunamadı!");
            enabled = false;
        }

        if (targetCamera == null && Camera.main != null)
            targetCamera = Camera.main.transform;
    }

    void LateUpdate()
    {
        if (!animator || !head) return;

        Quaternion animRot = head.rotation;

        Quaternion targetOffset = Quaternion.identity;

        // ---------------------------
        // CAMERA LOOK OFFSET
        // ---------------------------
        if (followCamera && targetCamera != null)
        {
            //Vector3 dir = targetCamera.position - head.position;

            Vector3 targetPos = new Vector3(targetCamera.position.x, targetCamera.position.y + 0.5f, targetCamera.position.z);
            Vector3 dir = targetPos - head.position;


            Quaternion lookRot = Quaternion.LookRotation(dir);

            Quaternion delta =
                Quaternion.Inverse(animRot) * lookRot;

            Vector3 euler = delta.eulerAngles;

            float lookYaw = NormalizeAngle(euler.y);
            float lookPitch = NormalizeAngle(euler.x);

            lookYaw = Mathf.Clamp(lookYaw, -maxYaw, maxYaw);
            lookPitch = Mathf.Clamp(lookPitch, -maxPitch, maxPitch);

            targetOffset = Quaternion.Euler(
                lookPitch + pitch,
                lookYaw + yaw,
                roll
            );
        }
        else
        {
            targetOffset = Quaternion.Euler(pitch, yaw, roll);
        }

        // ---------------------------
        // SMOOTH BLEND
        // ---------------------------
        currentOffset = Quaternion.Slerp(
            currentOffset,
            targetOffset,
            Time.deltaTime * smoothSpeed
        );

        head.rotation = animRot * currentOffset;
    }

    float NormalizeAngle(float angle)
    {
        if (angle > 180f) angle -= 360f;
        return angle;
    }
}
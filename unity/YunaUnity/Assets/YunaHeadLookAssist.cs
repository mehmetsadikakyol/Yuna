using UnityEngine;

[DefaultExecutionOrder(10000)]
public class HeadRotationOffset : MonoBehaviour
{
    [Header("Target Offset")]
    public float yaw = 30f;
    public float pitch = 0f;
    public float roll = 0f;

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
    }

    void LateUpdate()
    {
        if (!animator || !head) return;

        Quaternion animRot = head.rotation;

        Quaternion targetOffset =
            Quaternion.Euler(pitch, yaw, roll);

        currentOffset = Quaternion.Slerp(
            currentOffset,
            targetOffset,
            Time.deltaTime * smoothSpeed
        );

        head.rotation = animRot * currentOffset;
    }
}
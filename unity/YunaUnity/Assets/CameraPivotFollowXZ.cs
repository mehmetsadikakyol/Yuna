using UnityEngine;

public class CameraPivotFollowXZ : MonoBehaviour
{
    [Header("Target")]
    public Transform avatar;   // Avatar root (hips/root)

    [Header("Settings")]
    public bool followX = true;
    public bool followZ = true;

    private float initialY;

    void Start()
    {
        // Pivot’un Y’sini sabitle
        initialY = transform.position.y;
    }

    public void BindAvatar(GameObject avatarRoot)
    {
        if (avatarRoot == null) return;

        avatar = avatarRoot.transform;
    }

    void LateUpdate()
    {
        if (!avatar) return;

        Vector3 pos = transform.position;

        if (followX)
            pos.x = avatar.position.x;

        if (followZ)
            pos.z = avatar.position.z;

        pos.y = initialY; // Y HER ZAMAN SABİT

        transform.position = pos;
    }
}
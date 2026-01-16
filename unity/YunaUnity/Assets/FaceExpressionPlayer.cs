using UnityEngine;

public class FaceExpressionPlayer : MonoBehaviour
{
    public Animator animator;

    void Awake()
    {
        if (!animator)
            animator = GetComponent<Animator>();

        Debug.Log("[FaceExpression] Ready. Animator=" + (animator ? "OK" : "NULL"));

        PlaySmile();
    }

    public void PlaySmile()
    {
        if (!animator)
        {
            Debug.LogError("[FaceExpression] Animator missing!");
            return;
        }

        animator.Play("Smile", 0, 0f);
        Debug.Log("[FaceExpression] ▶️ Smile played");
    }
}
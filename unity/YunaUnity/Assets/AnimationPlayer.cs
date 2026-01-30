using UnityEngine;
using System.Collections;
using System.Collections.Generic;

public class AnimationPlayer : MonoBehaviour
{
    public Animator animator;

    [Header("Fallback Controller (assign AvatarAnimator here)")]
    public RuntimeAnimatorController fallbackController;

    // IDLE STATE'LER
    public string[] idleStateNames = { "Idle_5", "Idle_7", "Idle_8", "Idle_12", "Idle_13", "Idle_16", "Idle_24", "Idle_66" };

    public string[] talkStateNames = { "Talking_6", "Talking_9", "Talking_11", "Talking_12", "Talking_13", "Talking_17", };

    public string[] turnStateNames = { "Turn" };
    public string[] danceStateNames = { "Dance", "Dance_2" };
    public string[] waveStateNames = { "Wave", "Wave_2" };
    public string[] jumpStateNames = { "Jump" };
    public string[] clapStateNames = { "Clap" };
    public string[] kissStateNames = { "Kiss" };

    public float crossFadeDuration = 0.12f;

    private int[] idleHashes;
    private int[] talkHashes;
    private int[] turnHashes;
    private int[] danceHashes;
    private int[] waveHashes;
    private int[] jumpHashes;
    private int[] clapHashes;
    private int[] kissHashes;

    [Header("Reset Root After Action")]
    public bool resetPosition = true;
    public bool resetRotation = true;

    private Vector3 initialPos;
    private Quaternion initialRot;

    [Header("Smooth Reset")]
    public float resetDuration = 1.0f;
    public AnimationCurve resetCurve = AnimationCurve.EaseInOut(0,0,1,1);

    private Coroutine resetCoroutine;

    void Awake()
    {
        if (!animator)
            animator = GetComponent<Animator>();

        // ✅ Eğer Unity play'de controller'ı None yapıyorsa, burada geri bas
        if (animator && animator.runtimeAnimatorController == null && fallbackController != null)
        {
            animator.runtimeAnimatorController = fallbackController;

            // Rebind + 0 update = state machine toparlansın
            animator.Rebind();
            animator.Update(0f);

            Debug.Log($"[AP] Fallback controller applied: {fallbackController.name}", this);
        }

        // Root'u (Animator'ın bağlı olduğu objeyi) referans alıyoruz
        initialPos = animator.transform.position;
        initialRot = animator.transform.rotation;

        idleHashes = BuildHashes(idleStateNames);
        talkHashes = BuildHashes(talkStateNames);
        turnHashes = BuildHashes(turnStateNames);
        danceHashes = BuildHashes(danceStateNames);
        waveHashes = BuildHashes(waveStateNames);
        jumpHashes = BuildHashes(jumpStateNames);
        clapHashes = BuildHashes(clapStateNames);
        kissHashes = BuildHashes(kissStateNames);
    }

    int[] BuildHashes(string[] names)
    {
        if (names == null) return new int[0];
        int[] h = new int[names.Length];
        for (int i = 0; i < names.Length; i++)
            h[i] = Animator.StringToHash(names[i]);
        return h;
    }

    void Update()
    {
        if (!animator) return;

        var state = animator.GetCurrentAnimatorStateInfo(0);

        if (animator.IsInTransition(0))
            return;

        // 1) Action state’lerinden birinde miyiz? (Talk/Turn/Dance/Wave/Jump)
        if (IsInAny(state, talkHashes) ||
            IsInAny(state, turnHashes) ||
            IsInAny(state, danceHashes) ||
            IsInAny(state, waveHashes) ||
            IsInAny(state, jumpHashes) ||
            IsInAny(state, clapHashes) ||
            IsInAny(state, kissHashes))
        {
            // Action bitti mi?
            if (state.normalizedTime >= 1f)
            {
                PlayRandomIdle();
            }
            return; // Action oynarken Idle sistemi çalışmasın
        }

        // 2) Idle loop sistemi
        if (!state.IsTag("Idle"))
            return;

        if (state.normalizedTime < 1f)
            return;

        PlayRandomIdle();
    }

    bool IsInAny(AnimatorStateInfo state, int[] hashes)
    {
        for (int i = 0; i < hashes.Length; i++)
        {
            if (state.shortNameHash == hashes[i])
                return true;
        }
        return false;
    }

    void ResetRootToInitial()
    {
        if (resetCoroutine != null)
        StopCoroutine(resetCoroutine);

        resetCoroutine = StartCoroutine(SmoothResetRoot());
    }

    IEnumerator SmoothResetRoot()
    {
        Transform t = animator.transform;

        Vector3 startPos = t.position;
        Quaternion startRot = t.rotation;

        float time = 0f;

        while (time < resetDuration)
        {
            float normalized = time / resetDuration;
            float eased = resetCurve.Evaluate(normalized);

            if (resetPosition)
                t.position = Vector3.Lerp(startPos, initialPos, eased);

            if (resetRotation)
                t.rotation = Quaternion.Slerp(startRot, initialRot, eased);

            time += Time.deltaTime;
            yield return null;
        }

        // Final snap (precision)
        if (resetPosition)
            t.position = initialPos;

        if (resetRotation)
            t.rotation = initialRot;

        resetCoroutine = null;
    }

    // ───────────────────────────────────────────
    // ACTION CHOOSER
    // ───────────────────────────────────────────
    public void PlayRandomTalk()
    {
        int idx = Random.Range(0, talkHashes.Length);
        //Debug.Log("[Action] New Action: " + talkStateNames[idx]);
        animator.CrossFade(talkHashes[idx], crossFadeDuration, 0);
    }

    public void PlayRandomClap()
    {
        int idx = Random.Range(0, clapHashes.Length);
        //Debug.Log("[Action] New Action: " + clapStateNames[idx]);
        animator.CrossFade(clapHashes[idx], 0.033f, 0);
    }

    public void PlayRandomKiss()
    {
        int idx = Random.Range(0, kissHashes.Length);
        //Debug.Log("[Action] New Action: " + kissStateNames[idx]);
        animator.CrossFade(kissHashes[idx], 0.033f, 0);
    }

    public void PlayRandomDance()
    {
        int idx = Random.Range(0, danceHashes.Length);
        //Debug.Log("[Action] New Action: " + danceStateNames[idx]);
        animator.CrossFade(danceHashes[idx], crossFadeDuration, 0);
    }

    public void PlayRandomTurn()
    {
        int idx = Random.Range(0, turnHashes.Length);
        //Debug.Log("[Action] New Action: " + turnStateNames[idx]);
        animator.CrossFade(turnHashes[idx], crossFadeDuration, 0);
    }

    public void PlayRandomWave()
    {
        int idx = Random.Range(0, waveHashes.Length);
       // Debug.Log("[Action] New Action: " + waveStateNames[idx]);
        animator.CrossFade(waveHashes[idx], 0.033f, 0);
    }

    public void PlayRandomJump()
    {
        if (jumpHashes.Length == 0) return;
        int idx = Random.Range(0, jumpHashes.Length);
        //Debug.Log("[Action] New Action: " + jumpStateNames[idx]);
        animator.CrossFade(jumpHashes[idx], crossFadeDuration, 0);
    }

    // ───────────────────────────────────────────
    // IDLE CHOOSER
    // ───────────────────────────────────────────
    void PlayRandomIdle()
    {
        ResetRootToInitial();

        var state = animator.GetCurrentAnimatorStateInfo(0);

        int currentIdx = -1;
        for (int i = 0; i < idleHashes.Length; i++)
        {
            if (state.shortNameHash == idleHashes[i])
            {
                currentIdx = i;
                break;
            }
        }

        int nextIdx = Random.Range(0, idleHashes.Length);
        if (idleHashes.Length > 1 && currentIdx == nextIdx)
            nextIdx = (nextIdx + 1) % idleHashes.Length;

        //Debug.Log("[Idle] New Idle: " + idleStateNames[nextIdx]);
        animator.CrossFade(idleHashes[nextIdx], crossFadeDuration, 0);
    }

    public void PlayRandomIdleIfTalking()
    {
        if (!animator) return;

        var state = animator.GetCurrentAnimatorStateInfo(0);

        if (animator.IsInTransition(0))
            return;

        if (state.IsTag("Talking"))
        {
            //Debug.Log("RETURNING IDLE");
            PlayRandomIdle();
        }
        
      
    }
}
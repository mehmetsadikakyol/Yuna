using UnityEngine;
using System.IO;
using System.Collections;
using System.Collections.Generic;

[RequireComponent(typeof(MeshFilter), typeof(MeshRenderer))]
public class OpenCubeBackdrop : MonoBehaviour
{
    [Header("Dimensions")]
    public float width = 6.3f;
    public float height = 3f;
    public float depth = 6.3f;

    [Header("Materials")]
    public Material leftMat;
    public Material rightMat;
    public Material topMat;
    public Material bottomMat;
    public Material backMat;

    private List<Texture2D> loadedTextures = new List<Texture2D>();

    void Start()
    {
        Generate();
    }

    public void Generate()
    {
        Mesh mesh = new Mesh();
        mesh.name = "OpenCubeBackdrop";

        float w = width * 0.5f;
        float h = height * 0.5f;
        float d = depth * 0.5f;

        Vector3[] vertices = new Vector3[]
        {
            // BACK
            new Vector3(-w, -h,  d),
            new Vector3( w, -h,  d),
            new Vector3( w,  h,  d),
            new Vector3(-w,  h,  d),

            // LEFT
            new Vector3(-w, -h, -d),
            new Vector3(-w, -h,  d),
            new Vector3(-w,  h,  d),
            new Vector3(-w,  h, -d),

            // RIGHT
            new Vector3( w, -h,  d),
            new Vector3( w, -h, -d),
            new Vector3( w,  h, -d),
            new Vector3( w,  h,  d),

            // TOP
            new Vector3(-w,  h,  d),
            new Vector3( w,  h,  d),
            new Vector3( w,  h, -d),
            new Vector3(-w,  h, -d),

            // BOTTOM
            new Vector3(-w, -h, -d),
            new Vector3( w, -h, -d),
            new Vector3( w, -h,  d),
            new Vector3(-w, -h,  d),
        };

        Vector2[] uv = new Vector2[20];
        for (int i = 0; i < 5; i++)
        {
            uv[i * 4 + 0] = new Vector2(0, 0);
            uv[i * 4 + 1] = new Vector2(1, 0);
            uv[i * 4 + 2] = new Vector2(1, 1);
            uv[i * 4 + 3] = new Vector2(0, 1);
        }

        // ⚠️ TRIANGLES İÇERDEN GÖRÜNSÜN DİYE TERS
        int[] back = { 0,1,2, 0,2,3 };
        int[] left = { 4,5,6, 4,6,7 };
        int[] right = { 8,9,10, 8,10,11 };
        int[] top = { 12,13,14, 12,14,15 };
        int[] bottom = { 16,17,18, 16,18,19 };

        // Reverse helper
        Reverse(ref back);
        Reverse(ref left);
        Reverse(ref right);
        Reverse(ref top);
        Reverse(ref bottom);

        mesh.vertices = vertices;
        mesh.uv = uv;

        mesh.subMeshCount = 5;
        mesh.SetTriangles(back, 0);
        mesh.SetTriangles(left, 1);
        mesh.SetTriangles(right, 2);
        mesh.SetTriangles(top, 3);
        mesh.SetTriangles(bottom, 4);

        mesh.RecalculateNormals();
        mesh.RecalculateBounds();

        var mf = GetComponent<MeshFilter>();
        mf.sharedMesh = mesh;

        var mr = GetComponent<MeshRenderer>();
        mr.materials = new Material[]
        {
            backMat,
            leftMat,
            rightMat,
            topMat,
            bottomMat
        };
    }

    void Reverse(ref int[] tris)
    {
        for (int i = 0; i < tris.Length; i += 3)
        {
            int tmp = tris[i + 1];
            tris[i + 1] = tris[i + 2];
            tris[i + 2] = tmp;
        }
    }
    
    public IEnumerator LoadMaterialsFromStreamingAssets(string roomName)
    {
        foreach (var tex in loadedTextures)
        {
            if (tex != null)
                Destroy(tex);
        }

        loadedTextures.Clear();

        string basePath = Path.Combine(Application.streamingAssetsPath, "Textures");

        // Dosya isimlerini parametreye göre üret
        (Material mat, string fileName)[] matFiles = new (Material, string)[]
        {
            (leftMat,   $"{roomName}_Left.jpg"),
            (rightMat,  $"{roomName}_Right.jpg"),
            (topMat,    $"{roomName}_Top.jpg"),
            (bottomMat, $"{roomName}_Bottom.jpg"),
            (backMat,   $"{roomName}_Back.jpg")
        };

        foreach (var (mat, fileName) in matFiles)
        {
            string fullPath = Path.Combine(basePath, fileName);

            if (!File.Exists(fullPath))
            {
                Debug.LogError("File not found: " + fullPath);
                continue;
            }

            byte[] data = File.ReadAllBytes(fullPath);

            Texture2D tex = new Texture2D(2, 2, TextureFormat.RGB24, false);
            tex.LoadImage(data, true); // true = nonReadable (mobil için daha iyi)

            mat.mainTexture = tex;
            loadedTextures.Add(tex);

            yield return null; // frame'i kilitlememek için
        }
    }

}
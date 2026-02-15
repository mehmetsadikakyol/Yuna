using UnityEngine;

[RequireComponent(typeof(MeshFilter), typeof(MeshRenderer))]
public class HalfCylinderBackdrop : MonoBehaviour
{
    [Header("Shape")]
    [Range(90f, 360f)]
    public float angle = 160f;

    public float radius = 3f;
    public float height = 4f;

    [Range(8, 128)]
    public int segments = 48;

    [Header("Materials")]
    public Material bodyMaterial;
    public Material capMaterial;

    void Start()
    {
        Generate();
    }

    public void Generate()
    {
        MeshFilter mf = GetComponent<MeshFilter>();
        MeshRenderer mr = GetComponent<MeshRenderer>();

        Mesh mesh = new Mesh();
        mesh.name = "HalfCylinderBackdrop";

        float halfHeight = height * 0.5f;
        float rad = Mathf.Deg2Rad * angle;

        int bodyVertCount = (segments + 1) * 2;
        int capVertCount = segments + 2; // top center + ring
        int totalVerts = bodyVertCount + capVertCount * 2;

        Vector3[] vertices = new Vector3[totalVerts];
        Vector2[] uv = new Vector2[totalVerts];

        int bodyTriCount = segments * 6;
        int capTriCount = segments * 3 * 2;

        int[] bodyTriangles = new int[bodyTriCount];
        int[] capTriangles = new int[capTriCount];

        // ================= BODY =================

        for (int i = 0; i <= segments; i++)
        {
            float t = (float)i / segments;
            float theta = Mathf.Lerp(-rad * 0.5f, rad * 0.5f, t);

            float x = Mathf.Sin(theta) * radius;
            float z = Mathf.Cos(theta) * radius;

            int top = i * 2;
            int bottom = top + 1;

            vertices[top] = new Vector3(x, halfHeight, z);
            vertices[bottom] = new Vector3(x, -halfHeight, z);

            uv[top] = new Vector2(t, 1);
            uv[bottom] = new Vector2(t, 0);
        }

        int triIndex = 0;

        for (int i = 0; i < segments; i++)
        {
            int i0 = i * 2;
            int i1 = i0 + 1;
            int i2 = i0 + 2;
            int i3 = i0 + 3;

            bodyTriangles[triIndex++] = i0;
            bodyTriangles[triIndex++] = i2;
            bodyTriangles[triIndex++] = i1;

            bodyTriangles[triIndex++] = i2;
            bodyTriangles[triIndex++] = i3;
            bodyTriangles[triIndex++] = i1;
        }

        // ================= TOP CAP =================

        int vertOffset = bodyVertCount;
        int topCenterIndex = vertOffset;

        vertices[topCenterIndex] = new Vector3(0, halfHeight, 0);
        uv[topCenterIndex] = new Vector2(0.5f, 0.5f);

        for (int i = 0; i <= segments; i++)
        {
            float t = (float)i / segments;
            float theta = Mathf.Lerp(-rad * 0.5f, rad * 0.5f, t);

            float x = Mathf.Sin(theta) * radius;
            float z = Mathf.Cos(theta) * radius;

            int index = vertOffset + 1 + i;
            vertices[index] = new Vector3(x, halfHeight, z);
            uv[index] = new Vector2((x / radius + 1) * 0.5f, (z / radius + 1) * 0.5f);
        }

        int capTriIndex = 0;

        for (int i = 0; i < segments; i++)
        {
            int a = topCenterIndex;
            int b = vertOffset + 1 + i;
            int c = vertOffset + 1 + i + 1;

            capTriangles[capTriIndex++] = a;
            capTriangles[capTriIndex++] = c;
            capTriangles[capTriIndex++] = b;
        }

        // ================= BOTTOM CAP =================

        vertOffset += capVertCount;
        int bottomCenterIndex = vertOffset;

        vertices[bottomCenterIndex] = new Vector3(0, -halfHeight, 0);
        uv[bottomCenterIndex] = new Vector2(0.5f, 0.5f);

        for (int i = 0; i <= segments; i++)
        {
            float t = (float)i / segments;
            float theta = Mathf.Lerp(-rad * 0.5f, rad * 0.5f, t);

            float x = Mathf.Sin(theta) * radius;
            float z = Mathf.Cos(theta) * radius;

            int index = vertOffset + 1 + i;
            vertices[index] = new Vector3(x, -halfHeight, z);
            uv[index] = new Vector2((x / radius + 1) * 0.5f, (z / radius + 1) * 0.5f);
        }

        for (int i = 0; i < segments; i++)
        {
            int a = bottomCenterIndex;
            int b = vertOffset + 1 + i + 1;
            int c = vertOffset + 1 + i;

            capTriangles[capTriIndex++] = a;
            capTriangles[capTriIndex++] = c;
            capTriangles[capTriIndex++] = b;
        }

        // ================= APPLY =================

        mesh.vertices = vertices;
        mesh.uv = uv;

        mesh.subMeshCount = 2;
        mesh.SetTriangles(bodyTriangles, 0);
        mesh.SetTriangles(capTriangles, 1);

        mesh.RecalculateNormals();
        mesh.RecalculateBounds();

        mf.sharedMesh = mesh;

        mr.materials = new Material[]
        {
            bodyMaterial,
            capMaterial
        };
    }
}
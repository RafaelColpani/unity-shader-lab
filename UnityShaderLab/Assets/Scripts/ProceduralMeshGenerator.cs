using UnityEngine;
using UnityEngine.Rendering;

/// <summary>
/// Generates a subdivided Plane or UV Sphere mesh for procedural deformation
/// in vertex shaders (for example, water waves and ripple displacement).
/// Add this component to a GameObject with a MeshFilter and MeshRenderer.
/// </summary>
[ExecuteAlways]
[RequireComponent(typeof(MeshFilter), typeof(MeshRenderer))]
[DisallowMultipleComponent]
public sealed class ProceduralMeshGenerator : MonoBehaviour
{
    public enum PrimitiveType
    {
        Plane,
        UVSphere
    }

    [Header("Mesh Type")]
    [SerializeField] private PrimitiveType primitive = PrimitiveType.Plane;

    [Header("Plane Settings")]
    [SerializeField, Range(1, 256)] private int planeSegmentsX = 64;
    [SerializeField, Range(1, 256)] private int planeSegmentsZ = 64;
    [SerializeField] private Vector2 planeSize = new Vector2(10f, 10f);

    [Header("Sphere Settings")]
    [SerializeField, Range(3, 256)] private int sphereLongitudeSegments = 64;
    [SerializeField, Range(2, 128)] private int sphereLatitudeSegments = 32;
    [SerializeField, Min(0.001f)] private float sphereRadius = 1f;

    [Header("Output")]
    [SerializeField] private bool regenerateInEditor = true;
    [SerializeField] private bool generateOnEnable = true;
    [SerializeField] private MeshCollider targetMeshCollider;
    [SerializeField] private bool updateMeshCollider;

    private MeshFilter meshFilter;
    private Mesh generatedMesh;

    private void OnEnable()
    {
        if (generateOnEnable)
            GenerateMesh();
    }

    private void OnValidate()
    {
        planeSegmentsX = Mathf.Clamp(planeSegmentsX, 1, 256);
        planeSegmentsZ = Mathf.Clamp(planeSegmentsZ, 1, 256);
        sphereLongitudeSegments = Mathf.Clamp(sphereLongitudeSegments, 3, 256);
        sphereLatitudeSegments = Mathf.Clamp(sphereLatitudeSegments, 2, 128);
        sphereRadius = Mathf.Max(0.001f, sphereRadius);
        planeSize.x = Mathf.Max(0.001f, planeSize.x);
        planeSize.y = Mathf.Max(0.001f, planeSize.y);

        if (regenerateInEditor && !Application.isPlaying && isActiveAndEnabled)
            GenerateMesh();
    }

    /// <summary>Generate or regenerate the selected mesh.</summary>
    [ContextMenu("Generate Mesh")]
    public void GenerateMesh()
    {
        if (meshFilter == null)
            meshFilter = GetComponent<MeshFilter>();

        if (meshFilter == null)
        {
            Debug.LogError("ProceduralMeshGenerator requires a MeshFilter.", this);
            return;
        }

        Mesh newMesh = primitive == PrimitiveType.Plane
            ? BuildPlane()
            : BuildUvSphere();

        newMesh.name = primitive == PrimitiveType.Plane
            ? "Procedural Plane"
            : "Procedural UV Sphere";

        // Generated meshes are transient scene objects, not project assets.
        newMesh.hideFlags = HideFlags.DontSave;

        if (meshFilter.sharedMesh == generatedMesh)
            meshFilter.sharedMesh = null;

        if (targetMeshCollider != null && targetMeshCollider.sharedMesh == generatedMesh)
            targetMeshCollider.sharedMesh = null;

        ReleaseGeneratedMesh();
        generatedMesh = newMesh;
        meshFilter.sharedMesh = generatedMesh;

        if (updateMeshCollider && targetMeshCollider != null)
        {
            targetMeshCollider.sharedMesh = null;
            targetMeshCollider.sharedMesh = generatedMesh;
        }
    }

    [ContextMenu("Clear Generated Mesh")]
    public void ClearGeneratedMesh()
    {
        if (meshFilter == null)
            meshFilter = GetComponent<MeshFilter>();

        if (meshFilter != null && meshFilter.sharedMesh == generatedMesh)
            meshFilter.sharedMesh = null;

        if (targetMeshCollider != null && targetMeshCollider.sharedMesh == generatedMesh)
            targetMeshCollider.sharedMesh = null;

        ReleaseGeneratedMesh();
    }

    private Mesh BuildPlane()
    {
        int xSegments = planeSegmentsX;
        int zSegments = planeSegmentsZ;
        int vertexCount = (xSegments + 1) * (zSegments + 1);

        Vector3[] vertices = new Vector3[vertexCount];
        Vector3[] normals = new Vector3[vertexCount];
        Vector2[] uvs = new Vector2[vertexCount];
        int[] triangles = new int[xSegments * zSegments * 6];

        int vertexIndex = 0;
        for (int z = 0; z <= zSegments; z++)
        {
            float v = z / (float)zSegments;
            float positionZ = (v - 0.5f) * planeSize.y;

            for (int x = 0; x <= xSegments; x++)
            {
                float u = x / (float)xSegments;
                float positionX = (u - 0.5f) * planeSize.x;

                vertices[vertexIndex] = new Vector3(positionX, 0f, positionZ);
                normals[vertexIndex] = Vector3.up;
                uvs[vertexIndex] = new Vector2(u, v);
                vertexIndex++;
            }
        }

        int triangleIndex = 0;
        int rowSize = xSegments + 1;

        for (int z = 0; z < zSegments; z++)
        {
            for (int x = 0; x < xSegments; x++)
            {
                int a = z * rowSize + x;
                int b = a + 1;
                int c = a + rowSize;
                int d = c + 1;

                // Triangle winding produces normals facing local +Y.
                triangles[triangleIndex++] = a;
                triangles[triangleIndex++] = c;
                triangles[triangleIndex++] = b;

                triangles[triangleIndex++] = b;
                triangles[triangleIndex++] = c;
                triangles[triangleIndex++] = d;
            }
        }

        Mesh mesh = CreateMesh(vertexCount);
        mesh.vertices = vertices;
        mesh.normals = normals;
        mesh.uv = uvs;
        mesh.triangles = triangles;
        mesh.RecalculateTangents();
        mesh.RecalculateBounds();
        return mesh;
    }

    private Mesh BuildUvSphere()
    {
        int longitudeSegments = sphereLongitudeSegments;
        int latitudeSegments = sphereLatitudeSegments;
        int rowSize = longitudeSegments + 1;
        int vertexCount = (latitudeSegments + 1) * rowSize;

        Vector3[] vertices = new Vector3[vertexCount];
        Vector3[] normals = new Vector3[vertexCount];
        Vector2[] uvs = new Vector2[vertexCount];

        // Two triangles per grid cell, excluding the degenerate pole triangles.
        int triangleCapacity = longitudeSegments * latitudeSegments * 6;
        int[] triangleBuffer = new int[triangleCapacity];
        int triangleIndex = 0;

        int vertexIndex = 0;
        for (int latitude = 0; latitude <= latitudeSegments; latitude++)
        {
            float v = latitude / (float)latitudeSegments;
            float theta = v * Mathf.PI;
            float sinTheta = Mathf.Sin(theta);
            float cosTheta = Mathf.Cos(theta);

            for (int longitude = 0; longitude <= longitudeSegments; longitude++)
            {
                float u = longitude / (float)longitudeSegments;
                float phi = u * Mathf.PI * 2f;

                Vector3 normal = new Vector3(
                    sinTheta * Mathf.Cos(phi),
                    cosTheta,
                    sinTheta * Mathf.Sin(phi)
                ).normalized;

                vertices[vertexIndex] = normal * sphereRadius;
                normals[vertexIndex] = normal;
                uvs[vertexIndex] = new Vector2(u, 1f - v);
                vertexIndex++;
            }
        }

        for (int latitude = 0; latitude < latitudeSegments; latitude++)
        {
            for (int longitude = 0; longitude < longitudeSegments; longitude++)
            {
                int a = latitude * rowSize + longitude;
                int b = a + 1;
                int c = a + rowSize;
                int d = c + 1;

                // Skip degenerate triangles at the north and south poles.
                if (latitude > 0)
                {
                    triangleBuffer[triangleIndex++] = a;
                    triangleBuffer[triangleIndex++] = b;
                    triangleBuffer[triangleIndex++] = c;
                }

                if (latitude < latitudeSegments - 1)
                {
                    triangleBuffer[triangleIndex++] = b;
                    triangleBuffer[triangleIndex++] = d;
                    triangleBuffer[triangleIndex++] = c;
                }
            }
        }

        int[] triangles = new int[triangleIndex];
        System.Array.Copy(triangleBuffer, triangles, triangleIndex);

        Mesh mesh = CreateMesh(vertexCount);
        mesh.vertices = vertices;
        mesh.normals = normals;
        mesh.uv = uvs;
        mesh.triangles = triangles;
        mesh.RecalculateTangents();
        mesh.RecalculateBounds();
        return mesh;
    }

    private static Mesh CreateMesh(int vertexCount)
    {
        Mesh mesh = new Mesh
        {
            indexFormat = vertexCount > 65535 ? IndexFormat.UInt32 : IndexFormat.UInt16
        };

        return mesh;
    }

    private void ReleaseGeneratedMesh()
    {
        if (generatedMesh == null)
            return;

        if (Application.isPlaying)
            Destroy(generatedMesh);
        else
            DestroyImmediate(generatedMesh);

        generatedMesh = null;
    }

    private void OnDestroy()
    {
        if (meshFilter != null && meshFilter.sharedMesh == generatedMesh)
            meshFilter.sharedMesh = null;

        if (targetMeshCollider != null && targetMeshCollider.sharedMesh == generatedMesh)
            targetMeshCollider.sharedMesh = null;

        ReleaseGeneratedMesh();
    }
}

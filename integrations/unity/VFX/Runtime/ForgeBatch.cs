using UnityEngine;
using UnityEngine.Rendering;

namespace TextureForge.VFX
{
    // One dynamic mesh per depth/blending policy. A single upload covers all
    // particles in a layer. Corners are extruded per camera by TFVfxLayers.
    internal sealed class ForgeBatch
    {
        internal enum Brush { Mist, Star, Halo, Flame, Smoke, Ember, Flash, Ribbon, Bolt, Beam, Portal, Funnel }

        private struct Vertex
        {
            public Vector3 position, axis;
            public Vector4 uv, paint;
        }

        private readonly Mesh mesh;
        private readonly MeshRenderer renderer;
        private readonly Vertex[] vertices;
        private readonly ushort[] indices;
        private int count, indexCount;
        private const MeshUpdateFlags UploadFlags = MeshUpdateFlags.DontRecalculateBounds |
            MeshUpdateFlags.DontValidateIndices | MeshUpdateFlags.DontResetBoneBounds;

        public ForgeBatch(Transform root, Material material, int capacity)
        {
            vertices = new Vertex[capacity];
            indices = new ushort[capacity * 3];
            mesh = new Mesh { name = material.name, hideFlags = HideFlags.DontSave };
            mesh.MarkDynamic();
            mesh.SetVertexBufferParams(capacity,
                new VertexAttributeDescriptor(VertexAttribute.Position),
                new VertexAttributeDescriptor(VertexAttribute.Normal),
                new VertexAttributeDescriptor(VertexAttribute.TexCoord0, VertexAttributeFormat.Float32, 4),
                new VertexAttributeDescriptor(VertexAttribute.TexCoord1, VertexAttributeFormat.Float32, 4));
            mesh.SetIndexBufferParams(indices.Length, IndexFormat.UInt16);
            renderer = Attach(root, mesh, material);
        }

        public static MeshRenderer Attach(Transform root, Mesh mesh, Material material)
        {
            var item = new GameObject(material.name) { layer = root.gameObject.layer, hideFlags = HideFlags.DontSave };
            item.transform.SetParent(root, false);
            item.AddComponent<MeshFilter>().sharedMesh = mesh;
            var result = item.AddComponent<MeshRenderer>();
            result.sharedMaterial = material;
            result.shadowCastingMode = ShadowCastingMode.Off;
            result.receiveShadows = false;
            result.lightProbeUsage = LightProbeUsage.Off;
            result.reflectionProbeUsage = ReflectionProbeUsage.Off;
            result.motionVectorGenerationMode = MotionVectorGenerationMode.ForceNoMotion;
            return result;
        }

        public void Flush(float extent)
        {
            renderer.enabled = count != 0;
            if (count == 0) return;
            mesh.SetVertexBufferData(vertices, 0, 0, count, 0, UploadFlags);
            mesh.SetIndexBufferData(indices, 0, 0, indexCount, UploadFlags);
            var bounds = new Bounds(Vector3.zero, Vector3.one * (extent * 2));
            mesh.SetSubMesh(0, new SubMeshDescriptor(0, indexCount)
                { vertexCount = count, bounds = bounds }, UploadFlags);
            mesh.bounds = bounds;
            count = indexCount = 0;
        }

        public void Dispose() => ForgeRenderer.Destroy(mesh);

        private void Add(Vector3 position, Vector3 axis, Vector4 uv, Vector4 paint)
        {
            vertices[count++] = new Vertex { position = position, axis = axis, uv = uv, paint = paint };
        }

        private void Quad()
        {
            int v = count - 4;
            indices[indexCount++] = (ushort)v;
            indices[indexCount++] = (ushort)(v + 1);
            indices[indexCount++] = (ushort)(v + 2);
            indices[indexCount++] = (ushort)(v + 2);
            indices[indexCount++] = (ushort)(v + 1);
            indices[indexCount++] = (ushort)(v + 3);
        }

        public void Sprite(Brush brush, Vector3 center, float width, float height, float turn, Vector4 paint, float seed = 0)
        {
            if (paint.w <= .0001f) return;
            float sin = Mathf.Sin(turn), cos = Mathf.Cos(turn);
            var x = new Vector3(cos, sin, 0) * (width * .5f);
            var y = new Vector3(-sin, cos, 0) * (height * .5f);
            Add(center, -x - y, new Vector4(-1, -1, (int)brush, seed), paint);
            Add(center, x - y, new Vector4(1, -1, (int)brush, seed), paint);
            Add(center, y - x, new Vector4(-1, 1, (int)brush, seed), paint);
            Add(center, x + y, new Vector4(1, 1, (int)brush, seed), paint);
            Quad();
        }

        // Axis length encodes half-width. The camera-facing extrusion is shared
        // at adjacent knots to keep curved ribbons watertight.
        public void Knot(Brush brush, Vector3 point, Vector3 tangent, float width, float u, Vector4 paint, bool first)
        {
            Vector3 axis = tangent.normalized * (.5f * width);
            Add(point, axis, new Vector4(u, -1, (int)brush, 0), paint);
            Add(point, axis, new Vector4(u, 1, (int)brush, 0), paint);
            if (!first) Quad();
        }

        public void Disc(Brush brush, Vector3 center, Vector3 right, Vector3 up, Vector4 paint)
        {
            Add(center - right - up, Vector3.zero, new Vector4(-1, -1, (int)brush, 0), paint);
            Add(center + right - up, Vector3.zero, new Vector4(1, -1, (int)brush, 0), paint);
            Add(center - right + up, Vector3.zero, new Vector4(-1, 1, (int)brush, 0), paint);
            Add(center + right + up, Vector3.zero, new Vector4(1, 1, (int)brush, 0), paint);
            Quad();
        }

        // A fractured prism. Offset shoulders, tapered flanks and two
        // different terminations give each chip a dimensional silhouette.
        public void Shard(Vector3 center, Vector3 axis, Vector3 east, Vector3 north, float skew, float opacity)
        {
            Vector3 foot = center - axis * .47f - east * (.37f + skew * .34f);
            Vector3 tip = center + axis * .53f + east * (.58f * skew) + north * .27f;
            Vector3 a = center + east * .78f + axis * (.12f + skew * .12f);
            Vector3 b = center + north * .82f + axis * (.24f + skew * .11f);
            Vector3 c = center - east * .86f + axis * .17f;
            Vector3 d = center - north * .91f + axis * .09f + east * .19f;
            Vector3 e = center + east - axis * .19f;
            Vector3 f = center + north * .92f - axis * (.14f + skew * .11f);
            Vector3 g = center - east * .77f - axis * .31f + north * .15f;
            Vector3 h = center - north - axis * (.18f - skew * .14f);

            var crown = new Vector4(.48f, .11f, .41f, opacity);
            var side = new Vector4(.88f, .013f, .14f, opacity);
            var baseColor = new Vector4(.74f, .018f, .28f, opacity);
            Face(tip, a, b, crown, 1, .59f, .71f);
            Face(tip, b, c, baseColor, 1, .71f, .64f);
            Face(tip, c, d, crown, 1, .64f, .56f);
            Face(tip, d, a, baseColor, 1, .56f, .59f);
            Face(a, e, b, side, .59f, .28f, .71f, true);
            Face(f, b, e, side, .33f, .71f, .28f, true);
            Face(b, f, c, baseColor, .71f, .33f, .64f, true);
            Face(g, c, f, baseColor, .16f, .64f, .33f, true);
            Face(c, g, d, side, .64f, .16f, .56f, true);
            Face(h, d, g, side, .29f, .56f, .16f, true);
            Face(d, h, a, baseColor, .56f, .29f, .59f, true);
            Face(e, a, h, baseColor, .28f, .59f, .29f, true);
            Face(foot, f, e, baseColor, 0, .33f, .28f);
            Face(foot, g, f, side, 0, .16f, .33f);
            Face(foot, h, g, baseColor, 0, .29f, .16f);
            Face(foot, e, h, side, 0, .28f, .29f);
        }

        private void Face(Vector3 a, Vector3 b, Vector3 c, Vector4 paint,
            float ha, float hb, float hc, bool hideDiagonal = false)
        {
            Vector3 n = Vector3.Cross(b - a, c - a) * 1e5f;
            float interior = hideDiagonal ? 1 : 0;
            indices[indexCount++] = (ushort)count;
            indices[indexCount++] = (ushort)(count + 1);
            indices[indexCount++] = (ushort)(count + 2);
            Add(a, n, new Vector4(1, 0, 0, ha), paint);
            Add(b, n, new Vector4(interior, 1, 0, hb), paint);
            Add(c, n, new Vector4(interior, 0, 1, hc), paint);
        }

        public static Mesh Sphere(int detail)
        {
            int rings = 12 + detail * 6;
            int sides = rings * 2;
            var positions = new Vector3[(sides + 1) * (rings + 1)];
            var normals = new Vector3[positions.Length];
            var uv = new Vector2[positions.Length];
            var triangles = new int[(rings - 1) * sides * 6];
            int k = 0;
            for (int j = 0; j <= rings; j++)
            {
                float v = j / (float)rings, y = (v - .5f) * Mathf.PI;
                for (int i = 0; i <= sides; i++)
                {
                    float u = i / (float)sides, x = u * 2 * Mathf.PI;
                    int index = j * (sides + 1) + i;
                    normals[index] = new Vector3(Mathf.Sin(x) * Mathf.Cos(y), Mathf.Sin(y), Mathf.Cos(x) * Mathf.Cos(y));
                    positions[index] = normals[index] * .5f;
                    uv[index] = new Vector2(u, v);
                    if (i == sides || j == rings) continue;
                    int above = index + sides + 1;
                    if (j != 0)
                    {
                        triangles[k++] = index;
                        triangles[k++] = index + 1;
                        triangles[k++] = above;
                    }
                    if (j != rings - 1)
                    {
                        triangles[k++] = above;
                        triangles[k++] = index + 1;
                        triangles[k++] = above + 1;
                    }
                }
            }
            return new Mesh
            {
                name = "TextureForge VFX shell", hideFlags = HideFlags.DontSave,
                vertices = positions, normals = normals, uv = uv, triangles = triangles
            };
        }
    }
}

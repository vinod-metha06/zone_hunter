using System;
using System.Collections.Generic;
using UnityEngine;

namespace ZoneHunter
{
    /// <summary>
    /// Procedural URP Battle Royale environment: terrain + climbable mountains,
    /// paved cross/ring roads, enterable 2-floor buildings, trees, rocks, vehicles, and zone ring.
    /// </summary>
    public class WorldGenerator : MonoBehaviour
    {
        public bool IsBuilt { get; private set; }
        public float WorldSize { get; } = 900f;

        private GameObject _worldRoot;
        private Terrain _terrain;
        private GameObject _zoneCylinder;
        private readonly List<VehicleController3D> _vehicles = new List<VehicleController3D>();

        public IReadOnlyList<VehicleController3D> Vehicles => _vehicles;

        public float SampleHeight(float x, float z)
        {
            if (_terrain != null)
            {
                return _terrain.SampleHeight(new Vector3(x, 0f, z));
            }
            return ComputeProceduralHeight(x, z);
        }

        public static float ComputeProceduralHeight(float x, float z)
        {
            float distFromRoadNS = Mathf.Abs(x);
            float distFromRoadEW = Mathf.Abs(z);
            float ringDist = Mathf.Abs(Mathf.Sqrt(x * x + z * z) - 180f);
            float roadMask = Mathf.Clamp01((Mathf.Min(distFromRoadNS, distFromRoadEW, ringDist) - 9f) / 14f);

            float h = Mathf.Sin(x * 0.012f) * Mathf.Cos(z * 0.012f) * 2.2f
                    + Mathf.Sin(x * 0.032f + z * 0.025f) * 0.85f;

            // 6 Steep climbable mountains around the arena
            Vector3[] peaks = new Vector3[]
            {
                new Vector3(135f, 34f, 125f),
                new Vector3(-145f, 38f, 130f),
                new Vector3(140f, 32f, -140f),
                new Vector3(-135f, 36f, -135f),
                new Vector3(260f, 44f, 20f),
                new Vector3(-250f, 40f, -25f),
            };
            foreach (var p in peaks)
            {
                float d2 = (x - p.x) * (x - p.x) + (z - p.z) * (z - p.z);
                h += p.y * Mathf.Exp(-d2 / (65f * 65f));
            }

            return Mathf.Max(0f, h * roadMask + 2f);
        }

        public void BuildWorld(string roomId)
        {
            if (_worldRoot != null) Destroy(_worldRoot);
            _vehicles.Clear();

            _worldRoot = new GameObject("ArenaWorld");
            int seed = (roomId ?? "ZONE1").GetHashCode();
            var rand = new System.Random(seed);

            BuildTerrain();
            BuildRoads();
            BuildBuildings(rand);
            BuildTreesAndRocks(rand);
            BuildVehicles();
            BuildZoneIndicator();

            IsBuilt = true;
        }

        public void UpdateZone(float x, float z, float radius)
        {
            if (_zoneCylinder == null) return;
            _zoneCylinder.transform.position = new Vector3(x, 40f, z);
            _zoneCylinder.transform.localScale = new Vector3(radius * 2f, 80f, radius * 2f);
        }

        private void BuildTerrain()
        {
            int res = 129;
            var td = new TerrainData
            {
                heightmapResolution = res,
                size = new Vector3(WorldSize, 65f, WorldSize)
            };

            float[,] heights = new float[res, res];
            float half = WorldSize * 0.5f;
            for (int iz = 0; iz < res; iz++)
            {
                for (int ix = 0; ix < res; ix++)
                {
                    float wx = ((float)ix / (res - 1)) * WorldSize - half;
                    float wz = ((float)iz / (res - 1)) * WorldSize - half;
                    heights[iz, ix] = ComputeProceduralHeight(wx, wz) / td.size.y;
                }
            }
            td.SetHeights(0, 0, heights);

            var terrainGo = Terrain.CreateTerrainGameObject(td);
            terrainGo.name = "BattleRoyaleTerrain";
            terrainGo.transform.SetParent(_worldRoot.transform);
            terrainGo.transform.position = new Vector3(-half, 0f, -half);
            _terrain = terrainGo.GetComponent<Terrain>();
        }

        private void BuildRoads()
        {
            var roadMat = CreateMat(new Color(0.16f, 0.18f, 0.21f), 0.85f);
            CreateRoadStrip("Road_NS", new Vector3(0f, 2.05f, 0f), new Vector3(16f, 0.08f, WorldSize), roadMat);
            CreateRoadStrip("Road_EW", new Vector3(0f, 2.06f, 0f), new Vector3(WorldSize, 0.08f, 16f), roadMat);
        }

        private void CreateRoadStrip(string name, Vector3 pos, Vector3 scale, Material mat)
        {
            var go = GameObject.CreatePrimitive(PrimitiveType.Cube);
            go.name = name;
            go.transform.SetParent(_worldRoot.transform);
            go.transform.position = pos;
            go.transform.localScale = scale;
            go.GetComponent<Renderer>().sharedMaterial = mat;
        }

        private void BuildBuildings(System.Random rand)
        {
            var wallMat = CreateMat(new Color(0.55f, 0.52f, 0.48f), 0.85f);
            var roofMat = CreateMat(new Color(0.18f, 0.22f, 0.28f), 0.75f);

            for (int i = 0; i < 16; i++)
            {
                float bx = ((float)rand.NextDouble() - 0.5f) * 560f;
                float bz = ((float)rand.NextDouble() - 0.5f) * 560f;
                if (Mathf.Abs(bx) < 26f) bx += bx >= 0 ? 28f : -28f;
                if (Mathf.Abs(bz) < 26f) bz += bz >= 0 ? 28f : -28f;
                float by = SampleHeight(bx, bz);
                CreateTwoFloorBuilding(new Vector3(bx, by, bz), wallMat, roofMat);
            }
        }

        private void CreateTwoFloorBuilding(Vector3 origin, Material wallMat, Material roofMat)
        {
            var bGo = new GameObject("Building_2F");
            bGo.transform.SetParent(_worldRoot.transform);
            bGo.transform.position = origin;

            float w = 14f, d = 14f, h1 = 4.2f, h2 = 3.8f, t = 0.45f;

            // Ground floor slab & 2nd floor slab (with stair cutout)
            AddBox(bGo.transform, new Vector3(0, 0.1f, 0), new Vector3(w, 0.2f, d), wallMat);
            AddBox(bGo.transform, new Vector3(-2f, h1, 0), new Vector3(w - 4f, 0.25f, d), wallMat);
            AddBox(bGo.transform, new Vector3(0, h1 + h2, 0), new Vector3(w + 0.6f, 0.3f, d + 0.6f), roofMat);

            // Ground floor walls with doorway openings
            AddBox(bGo.transform, new Vector3(-4.5f, h1 * 0.5f, d * 0.5f), new Vector3(5f, h1, t), wallMat);
            AddBox(bGo.transform, new Vector3(4.5f, h1 * 0.5f, d * 0.5f), new Vector3(5f, h1, t), wallMat);
            AddBox(bGo.transform, new Vector3(-4.5f, h1 * 0.5f, -d * 0.5f), new Vector3(5f, h1, t), wallMat);
            AddBox(bGo.transform, new Vector3(4.5f, h1 * 0.5f, -d * 0.5f), new Vector3(5f, h1, t), wallMat);
            AddBox(bGo.transform, new Vector3(-w * 0.5f, h1 * 0.5f, 0), new Vector3(t, h1, d), wallMat);
            AddBox(bGo.transform, new Vector3(w * 0.5f, h1 * 0.5f, 0), new Vector3(t, h1, d), wallMat);

            // Ramp stairs to 2nd floor
            var ramp = AddBox(bGo.transform, new Vector3(4.8f, h1 * 0.5f, 0f), new Vector3(2.8f, 0.25f, 8.2f), roofMat);
            ramp.transform.localRotation = Quaternion.Euler(27f, 0f, 0f);
        }

        private void BuildTreesAndRocks(System.Random rand)
        {
            var trunkMat = CreateMat(new Color(0.32f, 0.20f, 0.10f), 0.92f);
            var leafMat = CreateMat(new Color(0.13f, 0.38f, 0.18f), 0.85f);
            var rockMat = CreateMat(new Color(0.42f, 0.44f, 0.47f), 0.94f);

            for (int i = 0; i < 90; i++)
            {
                float tx = ((float)rand.NextDouble() - 0.5f) * 760f;
                float tz = ((float)rand.NextDouble() - 0.5f) * 760f;
                if (Mathf.Abs(tx) < 12f || Mathf.Abs(tz) < 12f) continue;
                float ty = SampleHeight(tx, tz);
                float sc = 0.85f + (float)rand.NextDouble() * 0.65f;

                var tree = new GameObject("Tree");
                tree.transform.SetParent(_worldRoot.transform);
                tree.transform.position = new Vector3(tx, ty, tz);

                var trunk = GameObject.CreatePrimitive(PrimitiveType.Cylinder);
                trunk.transform.SetParent(tree.transform);
                trunk.transform.localPosition = new Vector3(0, 2.2f * sc, 0);
                trunk.transform.localScale = new Vector3(0.55f * sc, 2.2f * sc, 0.55f * sc);
                trunk.GetComponent<Renderer>().sharedMaterial = trunkMat;

                var canopy = GameObject.CreatePrimitive(PrimitiveType.Sphere);
                canopy.transform.SetParent(tree.transform);
                canopy.transform.localPosition = new Vector3(0, 5.2f * sc, 0);
                canopy.transform.localScale = Vector3.one * (3.8f * sc);
                canopy.GetComponent<Renderer>().sharedMaterial = leafMat;
            }

            for (int i = 0; i < 60; i++)
            {
                float rx = ((float)rand.NextDouble() - 0.5f) * 720f;
                float rz = ((float)rand.NextDouble() - 0.5f) * 720f;
                if (Mathf.Abs(rx) < 12f || Mathf.Abs(rz) < 12f) continue;
                float ry = SampleHeight(rx, rz);
                float rs = 1.6f + (float)rand.NextDouble() * 2.5f;

                var rock = GameObject.CreatePrimitive(PrimitiveType.Sphere);
                rock.name = "Boulder";
                rock.transform.SetParent(_worldRoot.transform);
                rock.transform.position = new Vector3(rx, ry + rs * 0.25f, rz);
                rock.transform.localScale = new Vector3(rs * 1.2f, rs * 0.7f, rs);
                rock.transform.rotation = Quaternion.Euler(rand.Next(0, 40), rand.Next(0, 360), rand.Next(0, 40));
                rock.GetComponent<Renderer>().sharedMaterial = rockMat;
            }
        }

        private void BuildVehicles()
        {
            Vector3[] spawns = new Vector3[]
            {
                new Vector3(4f, 0f, -18f),
                new Vector3(-4f, 0f, 45f),
                new Vector3(58f, 0f, 4f),
                new Vector3(-68f, 0f, -4f),
            };
            Color[] colors = new Color[]
            {
                new Color(0.86f, 0.15f, 0.15f),
                new Color(0.15f, 0.39f, 0.92f),
                new Color(0.95f, 0.62f, 0.04f),
                new Color(0.06f, 0.72f, 0.50f),
            };

            for (int i = 0; i < spawns.Length; i++)
            {
                var pos = spawns[i];
                pos.y = SampleHeight(pos.x, pos.z) + 0.8f;
                _vehicles.Add(VehicleController3D.Spawn(pos, colors[i], _worldRoot.transform));
            }
        }

        private void BuildZoneIndicator()
        {
            _zoneCylinder = GameObject.CreatePrimitive(PrimitiveType.Cylinder);
            _zoneCylinder.name = "BlueZone";
            _zoneCylinder.transform.SetParent(_worldRoot.transform);
            Destroy(_zoneCylinder.GetComponent<Collider>());
            _zoneCylinder.transform.position = new Vector3(0f, 40f, 0f);
            _zoneCylinder.transform.localScale = new Vector3(440f, 80f, 440f);

            var mat = new Material(Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard"));
            mat.color = new Color(0.15f, 0.55f, 1.0f, 0.18f);
            mat.SetFloat("_Surface", 1f);
            _zoneCylinder.GetComponent<Renderer>().sharedMaterial = mat;
        }

        private static GameObject AddBox(Transform parent, Vector3 localPos, Vector3 scale, Material mat)
        {
            var go = GameObject.CreatePrimitive(PrimitiveType.Cube);
            go.transform.SetParent(parent);
            go.transform.localPosition = localPos;
            go.transform.localScale = scale;
            go.GetComponent<Renderer>().sharedMaterial = mat;
            return go;
        }

        private static Material CreateMat(Color c, float roughness)
        {
            var shader = Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard");
            var m = new Material(shader);
            m.color = c;
            m.SetFloat("_Smoothness", 1f - roughness);
            return m;
        }
    }
}

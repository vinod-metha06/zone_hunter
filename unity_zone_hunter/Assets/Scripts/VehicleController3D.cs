using UnityEngine;

namespace ZoneHunter
{
    /// <summary>
    /// Drivable tactical SUV using Unity Rigidbody + 4 WheelColliders for grounded terrain suspension.
    /// </summary>
    [RequireComponent(typeof(Rigidbody))]
    public class VehicleController3D : MonoBehaviour
    {
        public float motorTorque = 1600f;
        public float brakeTorque = 2400f;
        public float maxSteerAngle = 32f;

        public float SpeedKmh => _rb != null ? _rb.linearVelocity.magnitude * 3.6f : 0f;

        private Rigidbody _rb;
        private WheelCollider[] _wheels = new WheelCollider[4];
        private Transform[] _wheelMeshes = new Transform[4];
        private float _throttle;
        private float _steer;

        public static VehicleController3D Spawn(Vector3 position, Color bodyColor, Transform parent)
        {
            var go = new GameObject("TacticalSUV");
            go.transform.SetParent(parent);
            go.transform.position = position;

            var rb = go.AddComponent<Rigidbody>();
            rb.mass = 1450f;
            rb.centerOfMass = new Vector3(0f, -0.35f, 0f);

            var vc = go.AddComponent<VehicleController3D>();
            vc.BuildChassisAndWheels(bodyColor);
            return vc;
        }

        private void Awake()
        {
            _rb = GetComponent<Rigidbody>();
        }

        public void SetDriverInput(float throttle, float steer)
        {
            _throttle = Mathf.Clamp(throttle, -1f, 1f);
            _steer = Mathf.Clamp(steer, -1f, 1f);
        }

        private void FixedUpdate()
        {
            if (_wheels[0] == null) return;
            float steerAngle = _steer * maxSteerAngle;
            _wheels[0].steerAngle = steerAngle;
            _wheels[1].steerAngle = steerAngle;

            float torque = _throttle * motorTorque;
            for (int i = 0; i < 4; i++)
            {
                _wheels[i].motorTorque = torque;
                _wheels[i].brakeTorque = Mathf.Abs(_throttle) < 0.05f ? brakeTorque * 0.25f : 0f;

                if (_wheelMeshes[i] != null)
                {
                    _wheels[i].GetWorldPose(out Vector3 pos, out Quaternion rot);
                    _wheelMeshes[i].position = pos;
                    _wheelMeshes[i].rotation = rot * Quaternion.Euler(0f, 0f, 90f);
                }
            }
        }

        private void BuildChassisAndWheels(Color bodyColor)
        {
            var shader = Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard");
            var bodyMat = new Material(shader) { color = bodyColor };
            bodyMat.SetFloat("_Smoothness", 0.65f);
            var tireMat = new Material(shader) { color = new Color(0.09f, 0.10f, 0.12f) };

            var hull = GameObject.CreatePrimitive(PrimitiveType.Cube);
            hull.transform.SetParent(transform);
            hull.transform.localPosition = new Vector3(0f, 0.65f, 0f);
            hull.transform.localScale = new Vector3(2.0f, 0.85f, 4.4f);
            hull.GetComponent<Renderer>().sharedMaterial = bodyMat;

            var cabin = GameObject.CreatePrimitive(PrimitiveType.Cube);
            cabin.transform.SetParent(transform);
            cabin.transform.localPosition = new Vector3(0f, 1.35f, 0.2f);
            cabin.transform.localScale = new Vector3(1.75f, 0.65f, 2.3f);
            cabin.GetComponent<Renderer>().sharedMaterial = bodyMat;

            Vector3[] wOffsets = new Vector3[]
            {
                new Vector3(-1.05f, 0.35f, 1.45f),
                new Vector3( 1.05f, 0.35f, 1.45f),
                new Vector3(-1.05f, 0.35f,-1.45f),
                new Vector3( 1.05f, 0.35f,-1.45f),
            };

            for (int i = 0; i < 4; i++)
            {
                var wcGo = new GameObject($"Wheel_{i}");
                wcGo.transform.SetParent(transform);
                wcGo.transform.localPosition = wOffsets[i];
                var wc = wcGo.AddComponent<WheelCollider>();
                wc.radius = 0.44f;
                wc.suspensionDistance = 0.28f;
                _wheels[i] = wc;

                var wm = GameObject.CreatePrimitive(PrimitiveType.Cylinder);
                Destroy(wm.GetComponent<Collider>());
                wm.transform.SetParent(transform);
                wm.transform.localScale = new Vector3(0.86f, 0.18f, 0.86f);
                wm.GetComponent<Renderer>().sharedMaterial = tireMat;
                _wheelMeshes[i] = wm.transform;
            }
        }
    }
}

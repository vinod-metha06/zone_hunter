using UnityEngine;

namespace ZoneHunter
{
    /// <summary>
    /// Smoothly interpolated remote player avatar with Head/Body hitboxes.
    /// </summary>
    public class OpponentAvatar : MonoBehaviour
    {
        public string PlayerId { get; private set; }
        public float Hp { get; private set; } = 100f;

        private Vector3 _targetPos;
        private float _targetYaw;

        public static OpponentAvatar Spawn(string id, string displayName, Vector3 pos)
        {
            var go = new GameObject($"Opponent_{id}");
            go.transform.position = pos;
            var av = go.AddComponent<OpponentAvatar>();
            av.PlayerId = id;
            av._targetPos = pos;
            av.BuildVisuals();
            return av;
        }

        public void UpdateRemoteState(Vector3 pos, float yaw, float hp, bool alive)
        {
            _targetPos = pos;
            _targetYaw = yaw;
            Hp = hp;
            gameObject.SetActive(alive && hp > 0f);
        }

        public void ApplyLocalDamage(float dmg)
        {
            Hp = Mathf.Max(0f, Hp - dmg);
            if (Hp <= 0f) gameObject.SetActive(false);
        }

        private void Update()
        {
            transform.position = Vector3.Lerp(transform.position, _targetPos, Time.deltaTime * 12f);
            transform.rotation = Quaternion.Slerp(transform.rotation, Quaternion.Euler(0f, _targetYaw, 0f), Time.deltaTime * 12f);
        }

        private void BuildVisuals()
        {
            var shader = Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard");
            var bodyMat = new Material(shader) { color = new Color(0.85f, 0.22f, 0.22f) };

            var body = GameObject.CreatePrimitive(PrimitiveType.Capsule);
            body.name = "Body";
            body.transform.SetParent(transform);
            body.transform.localPosition = new Vector3(0f, 0.95f, 0f);
            body.transform.localScale = new Vector3(0.55f, 0.65f, 0.45f);
            body.GetComponent<Renderer>().sharedMaterial = bodyMat;

            var head = GameObject.CreatePrimitive(PrimitiveType.Sphere);
            head.name = "Head";
            head.transform.SetParent(transform);
            head.transform.localPosition = new Vector3(0f, 1.72f, 0f);
            head.transform.localScale = Vector3.one * 0.36f;
        }
    }
}

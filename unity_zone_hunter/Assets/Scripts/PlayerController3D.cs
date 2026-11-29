using UnityEngine;

namespace ZoneHunter
{
    /// <summary>
    /// Smooth 3rd-person / 1st-person Battle Royale player controller with
    /// CharacterController ground detection, scope ADS, weapon firing, and vehicle boarding.
    /// </summary>
    [RequireComponent(typeof(CharacterController))]
    public class PlayerController3D : MonoBehaviour
    {
        public WorldGenerator worldGenerator;
        public Camera playerCamera;

        private CharacterController _cc;
        private Transform _avatarRoot;
        private Transform _weaponPivot;

        private Vector2 _moveInput;
        private float _yaw;
        private float _pitch = 10f;
        private float _verticalVel;
        private bool _isThirdPerson = true;
        private bool _isScoped;

        private float _hp = 100f;
        private int _ammo = 20;
        private float _fireCooldown;
        private VehicleController3D _currentVehicle;

        private void Awake()
        {
            _cc = GetComponent<CharacterController>();
            _cc.height = 1.8f;
            _cc.radius = 0.38f;
            _cc.center = new Vector3(0f, 0.9f, 0f);
            _cc.stepOffset = 0.55f;
            _cc.slopeLimit = 55f;

            BuildArticulatedAvatar();
        }

        private void Start()
        {
            if (worldGenerator != null)
            {
                float y = worldGenerator.SampleHeight(0f, 0f) + 0.5f;
                transform.position = new Vector3(0f, y, 0f);
            }
        }

        private void Update()
        {
            if (_fireCooldown > 0f) _fireCooldown -= Time.deltaTime;

            // Support keyboard/mouse testing in Unity Editor too
            float kx = Input.GetAxisRaw("Horizontal");
            float ky = Input.GetAxisRaw("Vertical");
            Vector2 move = new Vector2(
                Mathf.Abs(_moveInput.x) > 0.05f ? _moveInput.x : kx,
                Mathf.Abs(_moveInput.y) > 0.05f ? _moveInput.y : ky
            );
            if (Input.GetKeyDown(KeyCode.Space)) TriggerJump();

            if (_currentVehicle != null)
            {
                _currentVehicle.SetDriverInput(move.y, move.x);
                transform.position = _currentVehicle.transform.position + Vector3.up * 1.4f;
                _yaw = _currentVehicle.transform.eulerAngles.y;
                UpdateCamera();
                return;
            }

            Vector3 forward = Quaternion.Euler(0f, _yaw, 0f) * Vector3.forward;
            Vector3 right = Quaternion.Euler(0f, _yaw, 0f) * Vector3.right;
            Vector3 horiz = (forward * move.y + right * move.x);
            if (horiz.sqrMagnitude > 1f) horiz.Normalize();

            float speed = move.magnitude > 0.85f ? 8.5f : 5.4f;
            if (_cc.isGrounded && _verticalVel < 0f) _verticalVel = -2.5f;
            _verticalVel += Physics.gravity.y * 1.6f * Time.deltaTime;

            Vector3 velocity = horiz * speed + Vector3.up * _verticalVel;
            _cc.Move(velocity * Time.deltaTime);

            if (_avatarRoot != null)
            {
                _avatarRoot.rotation = Quaternion.Euler(0f, _yaw, 0f);
            }
            UpdateCamera();
        }

        public void SetMoveInput(float mx, float my) => _moveInput = new Vector2(mx, my);

        public void AddLookDelta(float dx, float dy)
        {
            float sens = _isScoped ? 0.08f : 0.22f;
            _yaw += dx * sens;
            _pitch = Mathf.Clamp(_pitch - dy * sens, -55f, 70f);
        }

        public void TriggerJump()
        {
            if (_currentVehicle == null && _cc.isGrounded)
            {
                _verticalVel = 7.8f;
            }
        }

        public void ToggleScope()
        {
            _isScoped = !_isScoped;
        }

        public void ToggleCameraPerspective()
        {
            _isThirdPerson = !_isThirdPerson;
            if (_avatarRoot != null) _avatarRoot.gameObject.SetActive(_isThirdPerson);
        }

        public void ReloadWeapon()
        {
            _ammo = 20;
        }

        public void FireWeapon()
        {
            if (_fireCooldown > 0f || _ammo <= 0 || playerCamera == null) return;
            _ammo--;
            _fireCooldown = 0.14f;

            Ray ray = playerCamera.ViewportPointToRay(new Vector3(0.5f, 0.5f, 0f));
            if (Physics.Raycast(ray, out RaycastHit hit, 280f))
            {
                var opponent = hit.collider.GetComponentInParent<OpponentAvatar>();
                if (opponent != null)
                {
                    float dmg = hit.collider.name == "Head" ? 55f : 28f;
                    opponent.ApplyLocalDamage(dmg);
                    ZoneHunterBridge.Instance?.NotifyHitOpponent(opponent.PlayerId, dmg);
                }
            }
        }

        public void ToggleNearbyVehicle()
        {
            if (_currentVehicle != null)
            {
                _currentVehicle.SetDriverInput(0f, 0f);
                Vector3 exitPos = _currentVehicle.transform.position + _currentVehicle.transform.right * 2.6f;
                exitPos.y = worldGenerator != null ? worldGenerator.SampleHeight(exitPos.x, exitPos.z) + 0.5f : exitPos.y;
                _currentVehicle = null;
                _cc.enabled = false;
                transform.position = exitPos;
                _cc.enabled = true;
                if (_avatarRoot != null) _avatarRoot.gameObject.SetActive(_isThirdPerson);
                return;
            }

            if (worldGenerator == null) return;
            VehicleController3D nearest = null;
            float bestDist = 6.5f;
            foreach (var v in worldGenerator.Vehicles)
            {
                if (v == null) continue;
                float d = Vector3.Distance(transform.position, v.transform.position);
                if (d < bestDist)
                {
                    bestDist = d;
                    nearest = v;
                }
            }
            if (nearest != null)
            {
                _currentVehicle = nearest;
                if (_avatarRoot != null) _avatarRoot.gameObject.SetActive(false);
            }
        }

        public UnityStateEvent BuildStateEvent()
        {
            return new UnityStateEvent
            {
                type = "state",
                x = transform.position.x,
                y = transform.position.y,
                z = transform.position.z,
                yaw = _yaw,
                speed = _currentVehicle != null ? _currentVehicle.SpeedKmh : _cc.velocity.magnitude * 3.6f,
                hp = _hp,
                ammo = _ammo,
                weapon = "MK14",
                scope = _isScoped ? "4x" : "1x",
                inVehicle = _currentVehicle != null
            };
        }

        private void UpdateCamera()
        {
            if (playerCamera == null) return;
            float targetFov = _isScoped ? 22f : (_currentVehicle != null ? 68f : 60f);
            playerCamera.fieldOfView = Mathf.Lerp(playerCamera.fieldOfView, targetFov, Time.deltaTime * 12f);

            Quaternion rot = Quaternion.Euler(_pitch, _yaw, 0f);
            if (_currentVehicle != null)
            {
                Vector3 desired = _currentVehicle.transform.position + Vector3.up * 2.2f - rot * Vector3.forward * 7.5f;
                playerCamera.transform.position = Vector3.Lerp(playerCamera.transform.position, desired, Time.deltaTime * 10f);
                playerCamera.transform.LookAt(_currentVehicle.transform.position + Vector3.up * 1.1f);
                return;
            }

            if (_isThirdPerson && !_isScoped)
            {
                Vector3 pivot = transform.position + Vector3.up * 1.55f + rot * Vector3.right * 0.45f;
                Vector3 desired = pivot - rot * Vector3.forward * 3.8f;
                if (Physics.Linecast(pivot, desired, out RaycastHit hit))
                {
                    desired = hit.point + hit.normal * 0.25f;
                }
                playerCamera.transform.position = desired;
                playerCamera.transform.rotation = rot;
            }
            else
            {
                playerCamera.transform.position = transform.position + Vector3.up * 1.62f;
                playerCamera.transform.rotation = rot;
            }
        }

        private void BuildArticulatedAvatar()
        {
            _avatarRoot = new GameObject("PlayerAvatar").transform;
            _avatarRoot.SetParent(transform);
            _avatarRoot.localPosition = Vector3.zero;

            var bodyMat = new Material(Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard"));
            bodyMat.color = new Color(0.18f, 0.24f, 0.34f);

            var torso = GameObject.CreatePrimitive(PrimitiveType.Capsule);
            Destroy(torso.GetComponent<Collider>());
            torso.transform.SetParent(_avatarRoot);
            torso.transform.localPosition = new Vector3(0f, 1.0f, 0f);
            torso.transform.localScale = new Vector3(0.5f, 0.55f, 0.35f);
            torso.GetComponent<Renderer>().sharedMaterial = bodyMat;

            var head = GameObject.CreatePrimitive(PrimitiveType.Sphere);
            Destroy(head.GetComponent<Collider>());
            head.transform.SetParent(_avatarRoot);
            head.transform.localPosition = new Vector3(0f, 1.68f, 0f);
            head.transform.localScale = Vector3.one * 0.32f;

            _weaponPivot = new GameObject("MK14").transform;
            _weaponPivot.SetParent(_avatarRoot);
            _weaponPivot.localPosition = new Vector3(0.28f, 1.25f, 0.32f);
            var rifle = GameObject.CreatePrimitive(PrimitiveType.Cube);
            Destroy(rifle.GetComponent<Collider>());
            rifle.transform.SetParent(_weaponPivot);
            rifle.transform.localScale = new Vector3(0.08f, 0.12f, 0.85f);
        }
    }
}

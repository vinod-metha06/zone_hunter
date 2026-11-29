using System;
using System.Collections.Generic;
using UnityEngine;

namespace ZoneHunter
{
    [Serializable]
    public class FlutterCommand
    {
        public string type;
        public string roomId;
        public string playerId;
        public float mx;
        public float my;
        public float dx;
        public float dy;
        public float zoneX;
        public float zoneZ;
        public float zoneRadius;
        public float hp;
        public List<RemotePlayerData> opponents;
    }

    [Serializable]
    public class RemotePlayerData
    {
        public string id;
        public string name;
        public float x;
        public float y;
        public float z;
        public float yaw;
        public float hp;
        public bool alive;
    }

    [Serializable]
    public class UnityStateEvent
    {
        public string type;
        public float x;
        public float y;
        public float z;
        public float yaw;
        public float speed;
        public float hp;
        public int ammo;
        public string weapon;
        public string scope;
        public bool inVehicle;
        public string targetId;
        public float damage;
    }

    /// <summary>
    /// Bridges Flutter (Android/iOS) messages with the Unity 3D Battle Royale scene.
    /// </summary>
    public class ZoneHunterBridge : MonoBehaviour
    {
        public static ZoneHunterBridge Instance { get; private set; }

        public WorldGenerator worldGenerator;
        public PlayerController3D playerController;

        private readonly Dictionary<string, OpponentAvatar> _opponents = new Dictionary<string, OpponentAvatar>();
        private float _syncTimer;

        private void Awake()
        {
            if (Instance != null && Instance != this)
            {
                Destroy(gameObject);
                return;
            }
            Instance = this;
            DontDestroyOnLoad(gameObject);
        }

        private void Start()
        {
            if (worldGenerator != null && !worldGenerator.IsBuilt)
            {
                worldGenerator.BuildWorld("ZONE1");
            }
        }

        private void Update()
        {
            _syncTimer += Time.deltaTime;
            if (_syncTimer >= 0.08f && playerController != null)
            {
                _syncTimer = 0f;
                SendPlayerState();
            }
        }

        /// <summary>
        /// Entry point called from Flutter via UnitySendMessage("ZoneHunterBridge", "OnFlutterMessage", json).
        /// </summary>
        public void OnFlutterMessage(string json)
        {
            if (string.IsNullOrEmpty(json)) return;
            FlutterCommand cmd;
            try
            {
                cmd = JsonUtility.FromJson<FlutterCommand>(json);
            }
            catch (Exception e)
            {
                Debug.LogWarning($"[ZoneHunterBridge] Invalid JSON: {e.Message}");
                return;
            }
            if (cmd == null) return;

            switch (cmd.type)
            {
                case "init_room":
                    if (worldGenerator != null) worldGenerator.BuildWorld(cmd.roomId ?? "ZONE1");
                    break;
                case "move":
                    if (playerController != null) playerController.SetMoveInput(cmd.mx, cmd.my);
                    break;
                case "look":
                    if (playerController != null) playerController.AddLookDelta(cmd.dx, cmd.dy);
                    break;
                case "jump":
                    if (playerController != null) playerController.TriggerJump();
                    break;
                case "fire":
                    if (playerController != null) playerController.FireWeapon();
                    break;
                case "scope":
                    if (playerController != null) playerController.ToggleScope();
                    break;
                case "camera":
                    if (playerController != null) playerController.ToggleCameraPerspective();
                    break;
                case "vehicle":
                    if (playerController != null) playerController.ToggleNearbyVehicle();
                    break;
                case "reload":
                    if (playerController != null) playerController.ReloadWeapon();
                    break;
                case "sync_state":
                    SyncRemoteState(cmd);
                    break;
            }
        }

        private void SyncRemoteState(FlutterCommand cmd)
        {
            if (worldGenerator != null && cmd.zoneRadius > 0f)
            {
                worldGenerator.UpdateZone(cmd.zoneX, cmd.zoneZ, cmd.zoneRadius);
            }
            if (cmd.opponents == null) return;

            foreach (var op in cmd.opponents)
            {
                if (string.IsNullOrEmpty(op.id)) continue;
                if (!_opponents.TryGetValue(op.id, out var avatar) || avatar == null)
                {
                    avatar = OpponentAvatar.Spawn(op.id, op.name, new Vector3(op.x, op.y, op.z));
                    _opponents[op.id] = avatar;
                }
                avatar.UpdateRemoteState(new Vector3(op.x, op.y, op.z), op.yaw, op.hp, op.alive);
            }
        }

        public void NotifyHitOpponent(string targetId, float damage)
        {
            var evt = new UnityStateEvent
            {
                type = "hit",
                targetId = targetId,
                damage = damage
            };
            SendToFlutter(JsonUtility.ToJson(evt));
        }

        private void SendPlayerState()
        {
            var evt = playerController.BuildStateEvent();
            SendToFlutter(JsonUtility.ToJson(evt));
        }

        private void SendToFlutter(string json)
        {
#if UNITY_ANDROID && !UNITY_EDITOR
            try
            {
                using (var jc = new AndroidJavaClass("com.zonehunter.unity.UnityBridgeReceiver"))
                {
                    jc.CallStatic("onUnityMessage", json);
                }
            }
            catch
            {
                // Receiver optional when running standalone
            }
#endif
        }
    }
}

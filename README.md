# ZoneHunter 🎯
**Real-World Battle Royale GPS Tag Game** built with Flutter & Supabase Realtime.

ZoneHunter transforms physical outdoor spaces into a live battle royale arena. Players hunt or evade on a live tactical GPS map with an animated collapsing safe zone ("the storm"), collect energy drinks, revive downed teammates, and tag enemies using a high-precision 1-meter proximity trigger.

---

## 🎮 Game Rules & Mechanics

### Roles
* **The Hunter (Red):** Track and eliminate all Shadows before the final zone timer runs out.
* **The Shadows (Green):** Scatter, loot energy drinks, stay inside the safe zone, revive fallen allies, and survive until the final zone timeout.

### Systems
1. **Collapsing Safe Zone (The Storm):**
   * Configurable by the host (Initial radius e.g. 500m down to 25m, total phases 2–6, wait times).
   * Smoothly animates on the tactical map as it contracts.
   * Shadows outside the safe zone take periodic damage (-5 to -20 HP/sec) with a pulsing red screen warning.
2. **Health, Downed State & Revives:**
   * Shadows have 100 HP. Reaching 0 HP or getting tagged causes a **Downed** state.
   * Alive teammates can run to a downed player ($\le 1\text{m}$ proximity) and **Hold to Revive for 5 seconds** to restore them to 50 HP.
3. **Energy Drinks & Map Pickups:**
   * Randomly spawned throughout the current safe zone on the GPS map.
   * Picked up automatically when walking within 5 meters.
   * **Health Drink:** Restores +50 HP.
   * **Extra Life (Totem):** Prevents instant downing once. **Note:** Extra lives are locked and cannot be used in the Final Zone (Sudden Death)!
4. **The 1-Meter Tag:**
   * Uses close-range proximity (BLE / Near-Ultrasonic Audio) so the Hunter can only tag when physically within 1 meter of a Shadow, preventing wall-hacks.

---

## 🛠️ Project Structure

```
zone_hunter/
├── pubspec.yaml
├── README.md
└── lib/
    ├── main.dart                      # App entry point & Theme
    ├── models/
    │   ├── player.dart                # Player state, HP, Role, Extra lives
    │   ├── game_room.dart             # Game session state & phase tracker
    │   ├── zone_config.dart           # Zone settings (radius, intervals, steps)
    │   └── pickup.dart                # Energy drinks & extra lives
    ├── services/
    │   ├── zone_engine.dart           # Haversine distance math, boundary checks, lerp
    │   ├── game_realtime_service.dart # Supabase Realtime broadcast & presence
    │   └── proximity_detector.dart    # 1-meter tag / revive verification logic
    ├── providers/
    │   └── game_state_provider.dart  # Central game loop & damage ticker
    └── ui/
        ├── lobby_screen.dart          # Host configuration & role selector
        ├── game_screen.dart           # Live tactical map HUD & 1m action buttons
        └── widgets/
            └── storm_overlay.dart     # Red flashing vignette when outside zone
```

---

## 🚀 Setup & Running

### 1. Free Supabase Backend (Zero Server Code)
1. Go to [supabase.com](https://supabase.com) and create a free project.
2. In **Project Settings > API**, copy your **Project URL** and **anon public Key**.
3. (Optional) Run [`supabase_setup.sql`](file:///Users/vinodmetha/.gemini/antigravity/scratch/zone_hunter/supabase_setup.sql) in the **Supabase SQL Editor** to authorize Realtime Broadcast & Presence.
4. Set your credentials using **any** of the following methods:
   * **Method A (In-App Dialog):** Launch the app and tap the Cloud icon in the Lobby Screen to paste your URL and Anon Key.
   * **Method B (Config File):** Edit [`lib/config/supabase_config.dart`](file:///Users/vinodmetha/.gemini/antigravity/scratch/zone_hunter/lib/config/supabase_config.dart) and set `_defaultUrl` and `_defaultAnonKey`.
   * **Method C (Compile-Time Environment Flags):**
     ```bash
     flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT_ID.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_PUBLIC_KEY
     ```

### 2. Run the App
```bash
cd zone_hunter
flutter pub get
flutter run
```

---

## 📱 Permissions
* **Android:** Ensure `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `BLUETOOTH_SCAN`, and `BLUETOOTH_ADVERTISE` are enabled in `android/app/src/main/AndroidManifest.xml`.
* **iOS:** Ensure `NSLocationWhenInUseUsageDescription` and `NSBluetoothAlwaysUsageDescription` are in `ios/Runner/Info.plist`.

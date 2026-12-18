# Shree Ram Agent
Offline member registration + portal auto-fill (Flutter, Android).

## Build
Push to `main` (or run **Actions → Build APK**) and download the APK artifact. Local:
```bash
flutter create . --org np.coop.shreeram --project-name shree_ram_agent --platforms android
# restore android/app/src/main/AndroidManifest.xml from this repo, then:
flutter pub get && flutter build apk --release
```

## Use
1. Fill the member (6 tabs: Basic, Address, Other, Photos, Group, Company). On *Basic*, **Scan citizenship (offline)** reads the card (front + optional back) with on-device ML Kit and fills name, father, address, citizenship no., issue district/date, DOB, gender. Yellow = check, orange = doubtful.
2. **Sync to Portal** → log in → *Share Setup → Member Entry* → **Auto-Fill**, **Attach All 4 Photos**, press the portal's **Save**, then **Mark as Synced**.
3. Blank fields are skipped, so portal defaults stay. Editing a member resets it to `Pending Sync`.

## Layout
- `lib/mapping.dart` – portal selectors (`label:First Name`, `#id`, `[name="..."]`). If Auto-Fill says `Not found: ...`, replace that entry. Group/Company entries are still `#REPLACE_...`.
- `lib/scan.dart` + `assets/citizen.js` – offline citizenship OCR (ML Kit Devanagari) and the parser ported from tamsuk.
- `assets/portal.js` – DOM find/fill/attach script injected into the WebView.
- `lib/member.dart` – fields, model, SQLite. `form.dart`, `sync.dart`, `compress.dart` (images → 110–130 KB JPEG).

Tip: debug build + `chrome://inspect` shows the portal DOM; dropdowns take option text (exact or partial); tap Auto-Fill again if state → district reloads.

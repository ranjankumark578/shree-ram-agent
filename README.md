# Shree Ram Agent
Offline member registration + portal auto-fill (Flutter, Android).

## Build
Run **Actions → Build APK → Run workflow** and download the APK artifact. Local:
```bash
flutter create . --org np.coop.shreeram --project-name shree_ram_agent --platforms android
# restore android/app/src/main/AndroidManifest.xml from this repo, then:
flutter pub get && flutter build apk --release
```

## Use
1. Fill the member (6 tabs: Basic, Address, Other, Photos, Group, Company). On *Basic*, **Scan citizenship (offline)** reads the card (front + optional back) with on-device ML Kit and fills name, father, address, citizenship no., issue district/date, DOB, gender. Yellow = check, orange = doubtful. If a key field is missing or doubtful, the scan automatically zooms in (enlarged, contrast-boosted pieces) and re-reads it in the background. Front + back are merged into ONE photo for the portal. **Check / zoom & fix from photo** (manual) lets you pinch-zoom a hard-to-read line, tap *Read*, and fill/correct that field. The Other tab has the same for the nominee.
2. **Sync to Portal** opens the portal in Chrome through a small proxy inside the app (keep the app open): a green bar with **Auto-Fill / Attach Photos / Mark Synced** is added to the portal page. The phone icon beside it syncs inside the app instead. Older flow: **Sync to Portal** → log in (it opens Share → Member Entry directly) → **Auto-Fill**, **Attach All 4 Photos**, press the portal's **Save**, then **Mark as Synced**.
3. The last unsaved new-member entry (fields, photos, scanned text) is kept and restored next time; the trash-sweep icon in the form's top bar clears everything. The browser icon next to *Sync to Portal* opens the portal link in Chrome (auto-fill only works in the in-app view).
4. The PDF icon on each member opens a printable A4 sheet (all details + photos): **Print / Save PDF** or **Download / Share**.
5. Blank fields are skipped, so portal defaults stay. Editing a member resets it to `Pending Sync`.

## Layout
- `lib/mapping.dart` – portal selectors (`label:First Name`, `#id`, `[name="..."]`). If Auto-Fill says `Not found: ...`, replace that entry. Group/Company entries are still `#REPLACE_...`.
- `lib/scan.dart` + `assets/citizen.js` – offline citizenship OCR (ML Kit Devanagari) and the parser ported from tamsuk.
- `assets/portal.js` – DOM find/fill/attach script injected into the WebView.
- `lib/member.dart` – fields, model, SQLite. `form.dart`, `sync.dart`, `compress.dart` (images → 110–130 KB JPEG).

Tip: debug build + `chrome://inspect` shows the portal DOM; dropdowns take option text (exact or partial); tap Auto-Fill again if state → district reloads.

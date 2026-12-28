# iOS Monetization Plan — One-Time Pro Unlock (`at_elements`)

> Historical plan. For 1.7, see [Monetization Plan v2](monies.md). Early adopters have six custom-item slots for creation and copying, unlimited imports and unlimited export length. New free installs have three custom-item slots and a 30-keyframe export cap.

Bundle ID: `zalivka.animation` (Drawing Cartoons PRO)  
Model: Freemium with a single one-time **Non-Consumable** In-App Purchase (StoreKit 2, iOS 17.0+). No subscriptions in v1.

---

## 1. Free vs. Pro Tier Summary

| Gate | Free Version | Pro (One-Time Unlock) | Hook Location in `at_elements` |
| :--- | :--- | :--- | :--- |
| **1. Export End-Logo** | 3s branded slate (180 frames at 60 fps) appended to the end of exported MP4 | Clean video export with no end-slate | `Shared/Loaders/JpegSequenceWriter.swift` (`OutroSlateRenderer.swift`) |
| **2. Project Slots** | Up to **6 user-saved scenes** (bundled demos `demo_space` and `intro_scene` excluded; overwriting an existing slot is always free) | Unlimited saved projects | `at_elements/Screens/SceneEditorScreen.swift` (`confirmSave`), `Shared/Loaders/IncomingScene.swift`, `at_elements/Screens/SavedScenesScreen.swift` |
| **3. Created Item Slots** | Up to **6 custom `.ati` items** (overwriting an existing item in `SkeletonSaveScreen` is always free) | Unlimited custom items | `at_elements/Screens/SkeletonSaveScreen.swift` (`applyNew`), `at_elements/Screens/CustomItemsListScreen.swift` (`confirmCopy`), `Shared/Loaders/IncomingItem.swift` |
| **4. Export Length Limit** | Early adopters (`< 1.7`): **unlimited keyframes**. New free installs (`>= 1.7`): export scenes up to **30 keyframes** (`scene.frames.count <= 30`). In-app editing and fullscreen preview length remain **unlimited**. | Export scenes of any length | `at_elements/Screens/SceneEditorScreen.swift` (`startVideoExport`) |

---

## 2. Detailed Feature Specifications

### 2.1 Logo at the End of Exported Video
- **Behavior:** Free exports leave the animation frames 100% unspoiled, then append a 3-second (180-frame at 60 fps) outro slate at `scene.width × scene.height` showing the app icon and `"Made with Drawing Cartoons PRO"`.
- **Implementation (`JpegSequenceWriter.writeJpegs` + `OutroSlateRenderer`):**
  - After `MovieGenerator.streamFrames(...)` finishes writing `0 ..< count`, check `AppSettings.exportOutroLogo` (DEBUG setting) / `!Purchases.shared.isPro`.
  - Render a single `CGImage` at `scene.width × scene.height` via `OutroSlateRenderer.render(width:height:)`, encode it to JPEG `Data` once, and write it to `fileURL(index: count + i)` for `i in 0..<180`, returning `count + 180`.
  - `JpegVideoAssembler` needs no FFmpeg filtergraph changes and works across all `SceneSizes`.

### 2.2 Limited Project Slots (Saved Scenes)
- **Storage:** `.ats` files in `SceneSaver.savedDirectory()`, listed via `SavedScenes.collect()`.
- **Excluding Seeded Demos:** `DemoSeeder.copyIfNeeded()` seeds `demo_space.ats` and `intro_scene.ats` into `savedDirectory()` on first run. Define `SavedScenes.userItems()` excluding bundled demo names so a fresh install starts at `0 / 6` used slots.
- **Overwrites Stay Free:**
  - In `SceneEditorScreen.confirmSave()`, compute target URL in `SceneSaver.savedDirectory()`.
  - If `FileManager.default.fileExists(atPath: targetURL.path)` is `true`, allow the save even when at the slot cap (so `saveFromLeave()` or saving progress on an existing project never traps the user).
  - If saving a **new** file and `!Purchases.shared.isPro && SavedScenes.userItems().count >= FreeLimits.maxProjectSlots`, present the Paywall sheet and keep the editor open.
- **Open-In Import (`IncomingScene.swift`):**
  - If importing an external `.ats` would create a new file above the slot limit, reject with a toast (`"Free version is limited to 6 saved projects"`) or trigger the paywall.
- **UI Counter (`SavedScenesGrid`):**
  - Display a slot badge (`"X / 6 Free Projects"`) when `!Purchases.shared.isPro`.

### 2.3 Limited Created Item Slots (Custom `.ati` Items)
- **Storage:** `.ati` files in `CustomItems.directory()`, listed via `CustomItems.collect()`. (`CustomsSeeder.removeSeeded()` already strips testdata on boot.)
- **Creation & Save Flow:**
  - Users can open `SkeletonScreen` and `BonePaper` freely to experiment and rig.
  - **New Item Save (`SkeletonSaveScreen.applyNew`):** If `!Purchases.shared.isPro && CustomItems.collect().count >= FreeLimits.maxCustomItems`, present the Paywall sheet.
  - **Existing Item Overwrite (`SkeletonSaveScreen` item cell tap → `onOverwrite`):** Always allowed for free so users can reuse their free slots.
  - **Duplicate (`CustomItemsListScreen.confirmCopy`):** Gate with Paywall when `CustomItems.collect().count >= FreeLimits.maxCustomItems`.
  - **Open-In Import (`IncomingItem.swift`):** Gate if `CustomItems.collect().count >= FreeLimits.maxCustomItems` and the destination file does not already exist.

### 2.4 Export Length Limit (30 Keyframes for New Free Installs; Unlimited for Early Adopters)
- **Behavior:**
  - Creating, pasting, editing, and previewing frames in `SceneEditorScreen` and `FullscreenPreviewScreen` have **no frame limit**.
  - When the user taps **Export** (`SceneEditorScreen.startVideoExport()`):
    - Early adopters (`firstInstalledVersion < 1.7`) have `FreeLimits.maxExportKeyframes == nil`, so they always proceed with a full export and never trigger `export_limit_hit`.
    - If `AppSettings.maxExportKeyframes` is `nil` (Pro, monetization disabled, or early adopter) or `scene.frames.count <= 30`, proceed with export.
    - If `AppSettings.maxExportKeyframes == 30 && scene.frames.count > 30`, present the Paywall sheet (`PaywallTrigger.exportFramesLimit`, no frame-truncation escape hatch).

---

## 3. StoreKit 2 Architecture

### 3.1 Constants (`FreeLimits`)
```swift
enum FreeLimits {
    static let proProductID = "zalivka.animation.pro"
    static let tightenedLimitsVersion = "1.7"
    static var isEarlyAdopter: Bool { Records.isEarlyAdopter(before: tightenedLimitsVersion) }
    static var maxProjectSlots: Int { isEarlyAdopter ? 6 : 3 }
    static var maxCustomItems: Int { isEarlyAdopter ? 6 : 3 }
    static var maxExportKeyframes: Int? { isEarlyAdopter ? nil : 30 } // nil = unlimited
    static var maxInstalledPacks: Int? { isEarlyAdopter ? nil : 3 } // nil = unlimited
    static let outroSlateFrames = 180 // 3s @ 60fps
}
```

### 3.2 `Purchases` Service (`Shared/Billing/Purchases.swift`)
- `@MainActor @Observable final class Purchases`:
  - `private(set) var isPro: Bool` — seeded on launch from `UserDefaults` cache for instant synchronous reads, then verified asynchronously via `Transaction.currentEntitlements`.
  - `private(set) var product: Product?` — loaded via `Product.products(for: [FreeLimits.proProductID])`.
  - `boot()` called from `at_elementsApp.init()`:
    1. Starts a background `Task` listening to `Transaction.updates` (handles interrupted purchases, Family Sharing, refunds/revocations).
    2. Runs `refreshEntitlements()` scanning `Transaction.currentEntitlements` for `.verified(let tx)` matching `FreeLimits.proProductID` with `tx.revocationDate == nil`.
    3. Fetches `Product` metadata for the paywall price label (`product.displayPrice`).
  - `purchase() async throws` — calls `product.purchase()`, verifies JWS signature, calls `await tx.finish()`, updates `isPro = true`.
  - `restore() async throws` — calls `try await AppStore.sync()` followed by `refreshEntitlements()`.

---

## 4. App Store Connect & Xcode Setup Checklist

1. **App Store Connect Agreements:**
   - Complete **Paid Apps Agreement**, tax forms, and banking in App Store Connect → Business.
2. **Create Non-Consumable IAP:**
   - App Store Connect → Apps → **Drawing Cartoons PRO** (`zalivka.animation`) → **Monetization → In-App Purchases** → `+`.
   - Type: **Non-Consumable**.
   - Product ID: `zalivka.animation.pro`.
   - Set Price Schedule, English localization (Display Name + Description), and upload a paywall screenshot for Review.
3. **Xcode Project (`at_elements.xcodeproj`):**
   - Signing & Capabilities → `+ Capability` → **In-App Purchase**.
   - Add `StoreKitConfig.storekit` with `zalivka.animation.pro` (Non-Consumable) and attach it to the `at_elements` scheme (`Run → Options → StoreKit Configuration`) for local testing.
4. **Paywall & Settings UI:**
   - Build `PaywallSheet.swift` showing the cohort-aware Free vs PRO comparison (export length is hidden for early adopters), dynamic `product.displayPrice` CTA, and **Restore Purchases** button (mandatory per App Review Guideline 3.1.1).
   - Add an **"Unlock Pro / Restore Purchases"** row inside `AppSettingsSheet.swift` so users can also upgrade or restore outside of limit prompts.
5. **Docs & Submission Metadata:**
   - Update `doc/publish/appstore.md` and `doc/submit_todo.md` to reflect the freemium + one-time Pro unlock model.
   - Include instructions in App Review notes explaining the 30-keyframe export cap for new free installs, unlimited export length for early adopters (`< 1.7`), 3-project/3-item/3-pack slots for new free installs (6/6 for early adopters), and how to trigger the paywall.

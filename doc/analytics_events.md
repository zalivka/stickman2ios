# Analytics Events — `at_elements` (iOS)

SDK: **PostHog iOS** (`posthog-ios` 3.98.2) via `at_elements/App/Analytics.swift`.
Host: `https://us.i.posthog.com`.

Automatic SDK capture:
- `captureApplicationLifecycleEvents = true` (default) → PostHog automatically sends `Application Installed`, `Application Updated`, `Application Opened`, `Application Backgrounded`.
- `captureScreenViews = false` → no automatic UIKit `$screen` swizzling; screens are tracked explicitly via `.analyticsScreen(_ name:)` (`Analytics.pushScreen` / `Analytics.popScreen`).
- `rageClickConfig.enabled = false` → rageclick autocapture disabled (rapid frame stepping / drawing triggers false positives).

---

## 1. Screen Names (`$screen` / `$screen_name`)

Tracked via `.analyticsScreen(...)` in `at_elements/App/Analytics.swift`. Maintaining an internal stack restores the parent screen context when `fullScreenCover` modals dismiss:

| Screen Name | View |
| :--- | :--- |
| `landing_make` | `LandingScreen` (MAKE tab) |
| `landing_load` | `LandingScreen` (LOAD tab) |
| `saved_scenes` | `SavedScenesScreen` |
| `scene_editor` | `SceneEditorScreen` |
| `custom_items_list` | `CustomItemsListScreen` |
| `skeleton_editor` | `SkeletonScreen` |
| `skeleton_preview` | `SkeletonPreviewScreen` |
| `bonepaper_draw` | `BonePaperScreen` (from `SkeletonScreen`) |
| `bonepaper_draw_bg` | `BonePaperScreen` (from `BgAnimatorScreen`) |
| `camera_animator` | `CameraAnimatorScreen` |
| `bg_animator` | `BgAnimatorScreen` |
| `audio_editor` | `AudioScreen` |
| `speed_effects` | `SpeedEffectsScreen` |
| `fullscreen_preview` | `FullscreenPreviewScreen` |

---

## 2. Super-Properties (Registered on Every Event)

Registered in `Analytics.boot()` and refreshed via `Analytics.refreshSuperProperties()` whenever monetization/entitlement state changes:

| Property | Type | Source |
| :--- | :--- | :--- |
| `storefront` | `String` | `Storefront.current?.countryCode` (3-letter StoreKit storefront code, e.g. `"RUS"`, `"USA"`) |
| `monetization_enabled` | `Bool` | `AppSettings.monetizationEnabled` |
| `is_pro` | `Bool` | `AppSettings.isPro` (currently backed by DEBUG paywall state; will use StoreKit 2 entitlements once IAP ships) |

---

## 2. Currently Recorded Events

### Core Creation, Export & Import

| Event | Properties | Where | Trigger | Android parity |
| :--- | :--- | :--- | :--- | :--- |
| `simple_tutorial_finished` | — | `SceneEditorScreen.swift` | User taps Play at the final step of the first-launch tutorial | `MainEditor.java` |
| `simple_tutorial_skipped` | — | `SceneEditorScreen.swift` | User taps Skip during the first-launch tutorial | `MainEditor.java` |
| `scene_opened` | `source: "new" \| "saved" \| "demo" \| "tutorial"`, `frames_number: Int` | `LandingScreen.swift`, `SavedScenesScreen.swift`, `SceneOpener.swift` | User opens a blank, saved, demo, or tutorial scene | — |
| `scene_saved` | — | `SceneEditorScreen.swift` | `SceneSaver.save` succeeds | `MainEditor.java` |
| `scene_shared` | — | `SavedScenesScreen.swift` | User taps Share on a saved `.ats` scene | — |
| `requested_video` | `frames_number: Int` | `SceneEditorScreen.swift` | User starts MP4 video export (≥ 2 frames) | `ShareFragment.java` |
| `video_export_finished` | `frames_number: Int`, `outro_logo: Bool`, `has_audio: Bool`, `duration_sec: Double` | `VideoExport.swift` | MP4 saved to Photos successfully | — |
| `video_export_failed` | `reason: "photos_denied" \| "cancelled" \| "error"` | `VideoExport.swift` | Export fails, is cancelled, or lacks Photos permission | — |
| `item_constructor_opened` | `source: "landing" \| "editor"` | `LandingScreen.swift`, `SceneEditorScreen.swift` | User opens the custom items list / constructor | — |
| `custom_item_saved` | `is_new: Bool`, `bones_count: Int`, `has_bonepaper_art: Bool` | `SkeletonScreen.swift` | `ItemSaver.save` or `saveInPlace` succeeds | — |
| `item_shared` | — | `CustomItemsListScreen.swift` | User taps Share on a custom `.ati` item | — |
| `entry_item` | — | `IncomingScene.swift` | `.ati` imported via Open-In or Settings → Import | `EntryActivity.java` |
| `entry_saved` | — | `IncomingScene.swift` | `.ats` imported via Open-In or Settings → Import | `EntryActivity.java` |
| `entry_pack` | — | `IncomingScene.swift` | `.atp` imported via Open-In or Settings → Import | `EntryActivity.java` |

### Monetization Funnel

| Event | Properties | Where | Trigger | Android parity |
| :--- | :--- | :--- | :--- | :--- |
| `slots_limit_hit` | `location: "load_grid" \| "save_sheet"`, `saved_count: Int` | `SavedScenesScreen.swift`, `SceneEditorScreen.swift` | Free user hits the 6-slot cap | — |
| `export_limit_hit` | `frames_number: Int` | `SceneEditorScreen.swift` | Free user attempts to export a scene longer than 50 keyframes | — |
| `save_override_recent` | `slots_full: Bool` | `SceneEditorScreen.swift` (`SaveProjectSheet`) | User confirms overriding a recent saved scene | — |
| `paywall_shown` | `source: "landing" \| "slots_limit_grid" \| "slots_limit_save" \| "item_slots_limit_save" \| "item_slots_limit_copy" \| "export_frames_limit" \| "settings"` | `PaywallSheet.swift` | Paywall sheet appears | — |
| `paywall_dismissed` | `source: String` | `PaywallSheet.swift` | Paywall sheet closes without purchase/restore tap | — |
| `purchase_started` | `product_id: String`, `source: String` | `PaywallSheet.swift` | User taps Unlock Pro | — |
| `purchased` | `product_id: String`, `source: String` | `PaywallSheet.swift` (DEBUG dummy; move to StoreKit 2 verified handler when IAP ships) | Purchase succeeds | `TrialSubsActivity.java` |
| `purchase_restored` | `found: Bool` | `PaywallSheet.swift` (dummy; move to StoreKit 2 restore handler when IAP ships) | User taps Restore Purchases | — |

---

## 3. Remaining Events To Add Later

### Pending StoreKit 2 Integration
| Event | Suggested properties | Where to fire | Why it matters |
| :--- | :--- | :--- | :--- |
| `purchase_failed` | `product_id: String`, `reason: "cancelled" \| "pending" \| "error"` | StoreKit 2 purchase handler | Spots billing/StoreKit failures vs user cancels (cannot fire until StoreKit 2 `Product.purchase()` is wired) |

### P1 — Feature Adoption (Android parity + iOS features)

| Event | Suggested properties | Where to fire | Android parity |
| :--- | :--- | :--- | :--- |
| `audio_activity_opened` | — | `AudioScreen.swift` (`onAppear`) | `AudioActivity.java` |
| `audio_chip_created` | `source: "bundled" \| "imported"` | `AudioScreen.swift` (`attach` / `placeOnRange`) | `AudioActivity.java` |
| `camera_tween_apply` | `tweening_name: String`, `channel: "motion" \| "color"` | `CameraAnimatorScreen.swift` (`applyTweenEasing`) | `CameraTweenAction.java` |
| `unit_tween_apply` | `tweening_name: String`, `channel: "motion" \| "color"` | `SceneEditorScreen.swift` (`applyTweenEasing`) | — |
| `bg_tween_apply` | `tweening_name: String` | `BgAnimatorScreen.swift` (`applyTweenEasing`) | — |
| `unit_effect_applied` | `effect: String` | `SceneEditorScreen.swift` | — |
| `camera_effect_applied` | `effect: String` | `CameraAnimatorScreen.swift` | — |
| `fbf_animation_applied` | `period: Int` | `FBFAnimationSheet.swift` | — |
| `speed_effects_applied` | `pivots_count: Int` | `SpeedEffectsScreen.swift` | — |
| `bone_split` | — | `SkeletonScreen.swift` | — |
| `bonepaper_drawn` | `target: "bone" \| "background"` | `SkeletonScreen.swift`, `BgAnimatorScreen.swift` | — |
| `bg_created` | `source: "draw" \| "photo"` | `BgAnimatorScreen.swift` / `BgChooserSheet.swift` | — |

### P2 — Error / Friction Signals

| Event | Suggested properties | Where to fire | Why it matters |
| :--- | :--- | :--- | :--- |
| `scene_save_failed` | `reason: String` (category, not raw path) | `SceneEditorScreen.swift` (`confirmSave` catch) | Catches save regressions in the field without relying only on Bugsnag crashes |
| `scene_load_failed` | `source: "saved" \| "demo" \| "import"` | `SceneOpener.swift` (`fail`) | Detects corrupt saved files or broken pack imports |
| `entry_import_failed` | `ext: String` | `IncomingScene.swift` (`IncomingFile.importURL` catch) | Shows if users try importing unsupported or broken `.ats`/`.ati`/`.atp` files |

---

## 4. Conventions

1. **All calls go through `Analytics.event(...)`** in `at_elements/App/Analytics.swift` — never import `PostHog` directly in screens.
2. **Low cardinality only**: never pass filenames, project titles, or free-text bubble strings as event names or property values.
3. **Reuse Android names** (`scene_saved`, `requested_video`, `audio_activity_opened`, `audio_chip_created`, `camera_tween_apply`, `purchased`) so cross-platform charts work out of the box.
4. **Update `PrivacyInfo.xcprivacy`** only if new data categories are added; the current manifest already covers Product Interaction, Device ID, and Coarse Location for Analytics.

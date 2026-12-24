# Monetization Plan v2 (`monies.md`)

Tighter free limits for new installs starting in **1.7** while strictly preserving every freedom `< 1.7` users already have (including unlimited `.atp` pack and `.ati` item imports), clear contextual messaging on `PaywallSheet` explaining both what is restricted and what Pro unlocks, fewer alert escape hatches hiding the paywall, and instrumentation/fixes for the StoreKit `"error"` failures seen in PostHog.

---

## 0. Current Baseline (PostHog, last 30d, real App Store installs)

- **594 installs** (586 on `1.6`, 8 on `1.5`)
- **Paywall funnel:** 151 viewed paywall (25.4%) -> 35 started checkout (23.2%) -> **8 purchased** (all `USA`)
- **Current limits vs actual usage:**
  - **Saved scenes (cap 6):** 252 savers — 78 (1), 41 (2), 30 (3), 21 (4), 12 (5), 12 (6), 58 (7+). Dropping cap 6 -> **3** roughly doubles the number of users who reach the cap (~103 vs ~58).
  - **Custom items (cap 6):** 121 savers — 45 (1), 18 (2), 16 (3), 7 (4), 4 (5), 5 (6), 26 (7+). Dropping cap 6 -> **3** adds ~16 users who stall at 4–6 items.
  - **Export length (cap 50 frames):** 84 exporters, 46 hit the >50 limit — but only **20** opened the paywall (`export_frames_limit`). The other 26 picked the free `"Export First 50 Frames"` button or cancelled the alert. Dropping cap 50 -> **30** expands reach sharply.
  - **Imported `.atp` packs (uncapped):** **112 users** imported 665 packs (~6/user).
  - **Imported `.ati` items:** **73 users** imported 685 items (~9.4/user).

---

## 1. Policy: Cohort Limits (`< 1.7` vs `>= 1.7`)

**Policy rule:** Users whose `firstInstalledVersion < 1.7` keep **everything** they have today, including **unlimited `.atp` pack imports and unlimited `.ati` item imports**.

> **Codebase correction (important!):** In `v1.6` (`commit 1c9bea8`), `Shared/Loaders/IncomingItem.swift:48` already gated `.ati` import against `CustomItems.canSave` (cap 6). Because the policy explicitly grants `< 1.7` users **unlimited `.ati` import**, we must **bypass the slot check in `IncomingItem.importURL` when `FreeLimits.isEarlyAdopter`** (so `< 1.7` users can import unlimited `.ati` files regardless of how many items are in `CustomItems`). Meanwhile, creating/duplicating items inside `SkeletonSaveScreen` / `CustomItemsListScreen` for `< 1.7` stays at their existing 6-slot limit (and creating/duplicating/importing `.ati` for `>= 1.7` shares the new 3-slot limit).

| Gate | Early Downloaders (`firstInstalledVersion < 1.7`) | New Installs (`firstInstalledVersion >= 1.7`) | Pro (One-Time Unlock) |
| :--- | :--- | :--- | :--- |
| **Export outro logo** | 3s slate | 3s slate | Clean export, no logo |
| **Export length** | **50** keyframes | **30** keyframes | Unlimited keyframes |
| **Saved scene slots** (`.ats` save + import) | **6** scenes | **3** scenes | Unlimited scenes |
| **Created custom item slots** (save + copy) | **6** items | **3** items | Unlimited custom items |
| **Imported `.ati` items** (`IncomingItem`) | **Unlimited** | Counts toward **3** item slots | Unlimited `.ati` imports |
| **Imported `.atp` packs** (`IncomingPack`) | **Unlimited** | **3** installed packs | Unlimited `.atp` packs |

### Single source of truth for active limits (`FreeLimits`)

Replace static constants (`defaultMaxProjectSlots`, `defaultMaxCustomItems`, `defaultMaxExportKeyframes`) with cohort-aware computed properties driven by `Records.firstInstalledVersion`:

```swift
enum FreeLimits {
    static let tightenedLimitsVersion = "1.7"
    /// Last `CFBundleVersion` shipped in 1.6 (`project.pbxproj` currently has 11).
    static let lastEarlyAdopterBuildNumber = 11

    static var isEarlyAdopter: Bool {
        Records.isEarlyAdopter(before: tightenedLimitsVersion)
    }

    static var maxProjectSlots: Int { isEarlyAdopter ? 6 : 3 }
    static var maxCustomItems: Int { isEarlyAdopter ? 6 : 3 }
    static var maxExportKeyframes: Int { isEarlyAdopter ? 50 : 30 }
    static var limitImportedItems: Bool { !isEarlyAdopter }
    static var maxInstalledPacks: Int? { isEarlyAdopter ? nil : 3 } // nil = unlimited
}
```

- **Version comparison:** Always use `version.compare(tightenedLimitsVersion, options: .numeric) == .orderedAscending` — never lexicographical `<` (which gets `"1.10" < "1.7"` wrong).
- **Debug override:** Add a DEBUG cohort toggle in `AppSettingsSheet` (`"Cohort: 1.7+ (3/3/30/3)"` vs `"Early adopter (<1.7)"`) so both tiers and paywall copy can be tested on one device without wiping `UserDefaults`.
- **Analytics super property:** Register `"first_installed_version": Records.firstInstalledVersion` and `"is_early_adopter": FreeLimits.isEarlyAdopter` in `Analytics.refreshSuperProperties()` so PostHog funnels can split `< 1.7` vs `>= 1.7`.

---

## 2. What To Do With Users Who Already Have > 3 Scenes / Items / Packs

Even with `< 1.7` grandfathered, a free user can legitimately hold more than the cap in three real cases:
1. **Delete & reinstall / new device:** `UserDefaults` wipes on uninstall, so `Records.firstInstalledVersion` would read `"1.7"` unless recovered from StoreKit `AppTransaction`.
2. **Pro refund / Family Sharing revocation:** User created 10 scenes, 12 items, and 8 packs while Pro, then entitlement was revoked.
3. **Device backup restore / `< 1.7` user importing > 6 `.ati` items:** Under the unlimited `.ati` import rule for `< 1.7`, an early adopter may already have 15 `.ati` items in `CustomItems.directory()`.

### 2.1 Preserve `< 1.7` Status Across Reinstalls (`AppTransaction.shared`)

`Records.firstInstalledVersion` is stored in `UserDefaults`. To keep `< 1.7` users protected even after reinstalling or switching phones:
- On `Records.boot()`, spawn a background `Task` that checks `try await AppTransaction.shared`.
- If `.verified(let tx)` and `Int(tx.originalAppVersion) <= FreeLimits.lastEarlyAdopterBuildNumber` (`11`), persist a `records.verifiedEarlyAdopter = true` flag in `UserDefaults` and refresh `Analytics.refreshSuperProperties()`.
- `Records.isEarlyAdopter(before:)` returns `true` if **either** `firstInstalledVersion < "1.7"` **or** `verifiedEarlyAdopter == true`.
- Note: `tx.originalAppVersion` on iOS is `CFBundleVersion` (`"10"`, `"11"`), NOT `CFBundleShortVersionString` (`"1.5"`, `"1.6"`). Verify against `project.pbxproj` (`CURRENT_PROJECT_VERSION = 11` for `1.6`) before tagging `1.7` (`12`).

### 2.2 Non-Destructive Over-Cap Behavior (Scenes, Items, Packs)

**Hard rule: Never delete, hide, lock, or block editing/exporting of anything already on disk.**

When `count >= limit` (including `count > limit`, e.g., `5 / 3`):

| Action | Behavior when at or over cap (`count >= limit`) |
| :--- | :--- |
| **View / open / play / share** existing scenes, items, packs | **Always allowed.** |
| **Edit & save over** an existing scene (`confirmSave(replacing:)`, same-name overwrite, `saveFromLeave`) | **Always allowed.** `SavedScenes.canSave` checks `fileExists(atPath:)` first. |
| **Edit & overwrite** an existing custom item (`SkeletonSaveScreen` tap-to-override or same-name) | **Always allowed.** `CustomItems.canSave` checks `fileExists(atPath:)` first. |
| **Re-install / update** an already-installed `.atp` pack (same `meta.mSysName`) | **Always allowed.** Check `InstalledPacks.contains(meta.mSysName)` first. |
| **Create new / duplicate / import new** scene, item (for `>= 1.7`), or pack (for `>= 1.7`) | **Blocked -> open `PaywallSheet`** with contextual restriction banner. |
| **Delete** existing scene, item, or pack | **Always allowed.** Once count drops below `limit`, creating/importing works again. |
| **Counter badge UI** (`SavedScenesScreen`, `CustomItemsListScreen`, pack list) | Render `"\(count) / \(maxSlots) FREE"` in red when `count >= maxSlots` (`5 / 3 FREE` renders cleanly). |

**Note on `< 1.7` users with unlimited `.ati` imports:**
- Because `< 1.7` users can import unlimited `.ati` files into `CustomItems.directory()`, they could easily have `12 / 6 FREE` in `CustomItemsListScreen` and still try to save a new hand-drawn item in `SkeletonSaveScreen`. That's fine under the non-destructive rule above: all 12 items stay usable, overwritable, and shareable; saving a *brand new* hand-drawn item shows the paywall (or they can override one). `usesLastFreeSlot` (`count == maxSlots - 1`) returns `false` when `count >= maxSlots`, so no bogus warning fires.
- Consider removing the `"Last Free Slot"` pre-warning alert for `>= 1.7` users (cap = 3): nagging on save #3 and blocking on save #4 is noisy.

---

## 3. Paywall Redesign: Prominent "What's Restricted" & "What You Get" Messaging

### The problem with the current `PaywallSheet.swift`

Look at `Shared/UI/PaywallSheet.swift:96-118`:
- Every trigger (`landing`, `export_frames_limit`, `slots_limit_save`, `item_slots_limit_save`, `settings`, etc.) shows the **exact same generic bullets**:
  - `"No logo at the end of your videos"`
  - `"Unlimited export length"`
  - `"Unlimited saved projects"`
  - `"Unlimited custom items"`
- It **never tells the user what the free limits actually are** (30 frames? 3 scenes? 3 packs? 50 frames?), and when opened from a blocked action, it **never says why they were stopped** (especially once we remove the intermediate `UIAlertController`!).

### New `PaywallSheet` Structure

Pass a structured `PaywallTrigger` (instead of a raw `String`) carrying both the analytics `source` and the exact restriction context:

```swift
enum PaywallTrigger: Equatable, Identifiable {
    case landing
    case settings
    case sideMenu
    case exportFramesLimit(sceneFrames: Int, maxFreeFrames: Int)
    case projectSlotsLimit(used: Int, max: Int, origin: String)      // save / import
    case customItemSlotsLimit(used: Int, max: Int, origin: String)   // save / copy / import
    case packLimit(used: Int, max: Int)                              // .atp import

    var source: String { ... } // preserves existing PostHog source names + adds pack_limit_import / slots_limit_import / item_slots_limit_import
}
```

#### 1. Prominent Restriction Callout (top of the offer column, shown whenever triggered by a limit)

A high-contrast, solid-fill callout strip (no slop: solid dark surface `#2E2424` with a crisp `1.5pt` `#D9383A` left/full border, `6pt` radius — no gradients, no badges, no emoji) directly above the Pro benefits so the user immediately knows **what was blocked and why**:

| Trigger | Prominent Restriction Message |
| :--- | :--- |
| `exportFramesLimit(sceneFrames: 48, maxFreeFrames: 30)` | **"Export limited to 30 keyframes"**<br>`This cartoon has 48 keyframes. Free exports stop at 30.` |
| `projectSlotsLimit(used: 3, max: 3, ...)` | **"Free limit: 3 saved cartoons"**<br>`You have 3 saved cartoons. Delete or overwrite one, or unlock Pro.` |
| `customItemSlotsLimit(used: 3, max: 3, ...)` | **"Free limit: 3 custom items"**<br>`You have 3 custom items. Delete or overwrite one, or unlock Pro.` |
| `packLimit(used: 3, max: 3)` | **"Free limit: 3 imported packs"**<br>`You have 3 imported packs. Delete a pack in Settings or the item list, or unlock Pro.` |
| `landing` / `settings` / `sideMenu` (voluntary open) | No red restriction banner — show `"Free vs PRO"` directly in the comparison rows below. |

#### 2. Prominent "Free Limit -> What You Get with PRO" List (cohort-aware!)

Instead of vague bullets (`"Unlimited export length"`), show **each exact free restriction paired with what Pro unlocks**, dynamically reflecting `FreeLimits` so `< 1.7` users never see false claims about 3-pack or 3-slot caps they don't have:

**For `>= 1.7` installs:**

| What's restricted (Free) | What you get with PRO |
| :--- | :--- |
| Export up to **30 keyframes** | **Unlimited** export length |
| **3** saved cartoons | **Unlimited** saved cartoons |
| **3** custom items (`.ati`) | **Unlimited** custom items & `.ati` imports |
| **3** imported packs (`.atp`) | **Unlimited** imported `.atp` packs |
| 3s logo at end of video | **Clean video**, no end logo |

**For `< 1.7` early adopters:**

| What's restricted (Free) | What you get with PRO |
| :--- | :--- |
| Export up to **50 keyframes** | **Unlimited** export length |
| **6** saved cartoons | **Unlimited** saved cartoons |
| **6** created custom items | **Unlimited** custom items |
| 3s logo at end of video | **Clean video**, no end logo |

**Visual layout in `PaywallSheet` (landscape & compact-height safe):**
- Keep the existing `RiderPreview` on the left and `ViewThatFits` on the right so it fits iPhone SE / iPhone landscape without clipping the CTA.
- Highlight the row matching the active trigger (e.g., if opened from `exportFramesLimit`, bold + accent-bar the **Export length** row) so the eye lands on the exact unlock they need in < 1 second.
- Format each row cleanly as two-column or inline contrast:
  - Example row: **`Unlimited export length`** (white, semibold) with muted free-cap contrast **`Free: 30 keyframes`** (right-aligned or inline `· Free: 30 frames` in `#FFFFFF` @ 58% opacity, or red-tinted `#F27474` on the triggered row).
- Keep the CTA prominent: **`Unlock Pro — $X.XX`** + **`One-time purchase. Pay once, keep forever.`**
- For `exportFramesLimit` only: optionally place a low-emphasis text link next to Restore/Privacy (`"Export first 30 frames"`), OR remove the free truncation escape hatch completely (recommended: test **no escape hatch first**, or demote it to a quiet footer link inside `PaywallSheet`, never a `UIAlertController` button before the paywall).

---

## 4. Imported `.atp` Packs Limit (3 Packs for `>= 1.7`) + Pack Deletion UX

### 4.1 Pack Deletion Already Exists — But It Is Hidden

In `Shared/UI/ItemChooserPanel.swift:226-253` and `Shared/Loaders/InstalledPacks.swift:129-153`:
- `InstalledPacks.delete(_ sysName: String)` already exists and deletes `{sys}.atp`, `~{sys}.atp`, and `{sys}.atp.bak` (blocking bundled packs).
- `ItemChooserPanel.packTile(_:)` already wires `.contextMenu` -> `"Delete"` on user-installed packs + cache/manifest cleanup.

**Why this isn't enough once packs are capped at 3:** Long-press on a tile inside the scene editor is invisible. A user importing a 4th `.atp` from Telegram/Safari/Files or Settings -> Import needs an obvious place to delete an installed pack.

### 4.2 Required Changes for Pack Gating + Discoverable Deletion

1. **Add `InstalledPacks.count()` & `InstalledPacks.canInstall(sysName:)`:**
   ```swift
   static func count() -> Int { archives().count }

   static func canInstall(sysName: String, maxPacks: Int? = FreeLimits.maxInstalledPacks) -> Bool {
       guard let maxPacks else { return true } // < 1.7 early adopters: unlimited
       if contains(sysName) { return true }     // updating an installed pack is always free
       return count() < maxPacks
   }
   ```
2. **Gate inside `IncomingPack.install` (after reading `meta.mSysName`, before `validateUserPack` / `commit`):**
   - Check `if AppSettings.limitProjectSlots && !InstalledPacks.canInstall(sysName: meta.mSysName)` -> throw `IncomingPack.Failure.packLimitReached(used: InstalledPacks.count(), max: limit)`.
   - Failing before `validateUserPack` / `commit` avoids writing a 140 MB temp archive only to reject it.
3. **Update `IncomingItem.importURL` for the `< 1.7` policy:**
   - Change line 48 from:
     `if AppSettings.limitProjectSlots && !CustomItems.canSave(name: name)`
     to:
     `if AppSettings.limitProjectSlots && FreeLimits.limitImportedItems && !CustomItems.canSave(name: name)`
   - This guarantees `< 1.7` users get unlimited `.ati` imports while `>= 1.7` users share the 3-item free limit.
4. **Open `PaywallSheet` when any file import hits a limit (don't just flash a 2.5s toast):**
   - Upgrade `IncomingFile.importURL(_:)` from `-> String` to `-> ImportOutcome`:
     ```swift
     enum ImportOutcome {
         case imported(String)
         case limitReached(PaywallTrigger, fallbackMessage: String)
         case failed(String)
     }
     ```
   - On `.limitReached(let trigger, _)`: log `pack_limit_hit` / `slots_limit_hit` / `item_slots_limit_hit` (`location: "import"`) and **present `PaywallSheet(trigger: trigger)` directly** from both `at_elementsApp.importIncoming(_:)` (Open-In) and `AppSettingsSheet.handleFileImport(_:)` (Settings -> Import).
5. **Make pack deletion discoverable:**
   - **`AppSettingsSheet`:** Add an `"Installed Packs"` row right below `"Import"` showing `"\(count) / 3"` (for `>= 1.7` non-Pro) or `"\(count)"` (for Pro / `< 1.7`), opening a simple list of user-installed packs with an explicit **Delete** button (confirmation alert -> `InstalledPacks.delete` + `ThumbCache.drop` + `Manifest.shared.requestRemoveUserPack` + `.installedPacksDidChange`).
   - **`ItemChooserPanel`:** For `>= 1.7` non-Pro users, show a `"IMPORTED PACKS  \(count) / 3 FREE"` section header (or compact count label) and a small visible trash/menu control on user-installed pack tiles alongside the existing `.contextMenu`.

---

## 5. Remove Intermediate Alert Escape Hatches

Every free-limit alert currently sits *in front* of `PaywallSheet` and leaks users before they ever see the offer:

1. **Export frame limit (`SceneEditorScreen.swift:629-639`):**
   - Currently: 3-button `UIAlertController` with `"Export First 50 Frames"`. 26 of 46 users took the escape hatch or cancelled and never saw `PaywallSheet`.
   - **Change:** Open `PaywallSheet(trigger: .exportFramesLimit(sceneFrames: scene.frames.count, maxFreeFrames: FreeLimits.maxExportKeyframes))` directly on Export tap.
2. **Saved scene slots full (`SceneEditorScreen.swift:610-617`):**
   - Currently: `"Need More Space?"` alert -> `"Upgrade to Pro"` / `"Cancel"`.
   - **Change:** Open `PaywallSheet(trigger: .projectSlotsLimit(used: savedCount, max: FreeLimits.maxProjectSlots, origin: "save"))` directly.
3. **Custom item slots full (`SkeletonSaveScreen.swift:105-112`, `CustomItemsListScreen.swift:101-108`):**
   - Currently: `"Need More Space?"` alert -> `"Upgrade to Pro"` / `"Cancel"`.
   - **Change:** Open `PaywallSheet(trigger: .customItemSlotsLimit(used: items.count, max: FreeLimits.maxCustomItems, origin: ...))` directly.

Because `PaywallSheet` now carries the prominent restriction callout (§3), removing those alerts loses **zero** clarity while dramatically increasing paywall impressions.

---

## 6. Why `purchase_failed` Has `reason = "error"` (Root Cause Analysis + Fix Plan)

### What the PostHog data shows

Querying all 11 `purchase_failed` (`reason = "error"`) events across 6 distinct users shows **two distinct failure modes**:

#### Pattern A — Instant failure (12–67 ms after `purchase_started`) — **10 of 11 events (5 of 6 users)**
- **4 users on v1.5 (`iOS 26.1` / `iPadOS 26.1`, all `USA`, Dec 8 `00:32–01:43 UTC`)**:
  - `cda5e613`: failed in 20 ms, 23 ms, 22 ms across 3 taps.
  - `b0d67297`: failed in 12 ms, retried 4s later -> 29 ms.
  - `c0e63610` & `6cd3df08`: failed within ~300 ms (`6cd3df08` retried 1 min later and got `cancelled`, meaning the StoreKit sheet worked on retry).
  - **Likely cause:** Launch-day IAP propagation delay or App Review sandbox devices testing `v1.5` right after approval.
- **1 user on v1.6 (`56a7f1af`, `USA`, `iOS 27.0.1`, Dec 13 & Dec 18)**:
  - Dec 13: `purchase_started` -> **67 ms** -> `purchase_failed (error)`.
  - Dec 18: `purchase_started` -> **39 ms** -> `purchase_failed (error)`, retried 2s later -> **22 ms** -> `purchase_failed (error)`.
  - **12–67 ms cannot be a server round-trip** — `storekitd` rejected it locally before a payment sheet ever opened.

#### Pattern B — Delayed failure (4.35 s after `purchase_started`) — **1 of 11 events (1 user)**
- **`6091279f` on v1.6 (`IRQ`, `iPadOS 17.6.1`, Dec 13 `15:07 UTC`)**:
  - `purchase_started` -> **4.35 s** -> `purchase_failed (error)`.
  - Genuine network, storefront, or billing/payment-method failure in Iraq (`IRQ`).

### Why we are currently blind (`Shared/Billing/Purchases.swift:80-148`)

1. Four different code paths all emit the exact same `"reason": "error"` with no error details and no `Bugsnag.notifyError`:
   - `guard let product` (`product == nil`) -> `"error"`
   - `.unverified(tx, error)` -> `"error"`
   - `@unknown default` -> `"error"`
   - `catch` (all `Product.PurchaseError` / `StoreKitError` / `NSError`) -> `"error"`
2. `purchase_failed` omits `"source"` completely (`(null)` in PostHog).
3. Most probable local 20–67 ms culprits on `56a7f1af`:
   - **`Product.PurchaseError.purchaseNotAllowed`** — Screen Time / Content & Privacy Restrictions ("In-App Purchases: Don't Allow"). Extremely common on kids' iPads/iPhones (Drawing Cartoons' core audience). Fails locally in ~20–60 ms every time.
   - **Missing `confirmIn:` `UIWindowScene` on iOS 18.2+ / 26+ / 27+** — calling plain `product.purchase()` from inside a SwiftUI `.sheet` can fail to resolve the active window scene; Apple added `product.purchase(confirmIn: scene)` specifically for this.
   - **`Product.PurchaseError.productUnavailable` / `StoreKitError.notAvailableInStorefront` / no Apple Account signed in**.

### Fixes for StoreKit Errors

1. **Instrument exact errors in `Purchases.swift`:**
   - Replace catch-all `"error"` with specific `reason` values:
     `"product_unavailable"`, `"unverified"`, `"purchase_not_allowed"`, `"product_unavailable_storekit"`, `"network"`, `"not_available_in_storefront"`, `"system_error"`, `"unknown_error"`.
   - Always include `"source": source`, `"error_domain": (error as NSError).domain`, `"error_code": (error as NSError).code`, `"error_desc": String(describing: error)`.
   - Send unexpected errors (excluding `cancelled`, `pending`, `purchaseNotAllowed`, `networkError`) to `Bugsnag.notifyError(error)`.
   - Log `product_load_failed` when `Product.products(for:)` throws or returns `[]`.
2. **Human message for Screen Time restrictions:**
   - When catching `Product.PurchaseError.purchaseNotAllowed`, return:
     `"In-App Purchases are turned off in Screen Time / Restrictions on this device."`
3. **Use `product.purchase(confirmIn:)` on iOS 18.2+:**
   - Resolve the foreground active `UIWindowScene` and pass it into `product.purchase(confirmIn: scene)` on `#available(iOS 18.2, *)`.

---

## 7. Implementation Checklist (Order of Execution)

1. **StoreKit diagnostics & fixes (`Shared/Billing/Purchases.swift`, `Shared/UI/PaywallSheet.swift`):**
   - Specific `purchase_failed` reasons + `source` + `error_domain`/`error_code` + Bugsnag reporting.
   - `product_load_failed` event.
   - Friendly message for `Product.PurchaseError.purchaseNotAllowed`.
   - `product.purchase(confirmIn:)` on iOS 18.2+.
2. **Cohort / Grandfathering (`Shared/Model/Records.swift`, `Shared/Model/AppSettings.swift`, `at_elements/App/Analytics.swift`):**
   - Add `FreeLimits` (`< 1.7`: 50 frames / 6 scenes / 6 created items / unlimited `.ati` import / unlimited `.atp` packs; `>= 1.7`: 30 / 3 / 3 / 3 / 3).
   - Add async `AppTransaction.shared` check against `lastEarlyAdopterBuildNumber = 11` to survive reinstalls.
   - Register `first_installed_version` and `is_early_adopter` super properties in PostHog.
   - Update `IncomingItem.importURL` to skip the slot limit when `!FreeLimits.limitImportedItems` (`< 1.7`).
   - Replace hardcoded `AppSettings.defaultMax*` references with `FreeLimits.*`.
   - Add DEBUG cohort switcher in `AppSettingsSheet`.
3. **Paywall Redesign (`Shared/UI/PaywallSheet.swift` + all callers):**
   - Introduce `PaywallTrigger` enum.
   - Add the prominent restriction callout banner when triggered by a limit.
   - Replace generic bullets with cohort-aware `"Free limit -> What you get with PRO"` comparison rows, highlighting the row that triggered the paywall.
   - Remove intermediate `UIAlertController` escape hatches in `SceneEditorScreen`, `SkeletonSaveScreen`, and `CustomItemsListScreen` so blocked actions open `PaywallSheet(trigger:)` directly.
4. **Imported Pack Limit & Deletion UX (`Shared/Loaders/InstalledPacks.swift`, `Shared/Loaders/IncomingPack.swift`, `Shared/Loaders/IncomingScene.swift`, `Shared/UI/AppSettingsSheet.swift`, `Shared/UI/ItemChooserPanel.swift`, `at_elements/App/at_elementsApp.swift`):**
   - Add `InstalledPacks.count()` / `canInstall(sysName:)` and `IncomingPack.Failure.packLimitReached(used:max:)`.
   - Upgrade `IncomingFile.importURL` to return `ImportOutcome` so `.limitReached` opens `PaywallSheet(trigger:)` from both Open-In and Settings -> Import.
   - Add `"Installed Packs"` manager list with visible Delete buttons in `AppSettingsSheet`.
   - Add `X / 3 FREE` counter and discoverable delete control on user packs in `ItemChooserPanel`.
5. **App Store Review Notes (`doc/submit_todo.md`):**
   - Document the `1.7` free limits (`30` keyframes, `3` scenes, `3` items, `3` imported packs), grandfathering for `< 1.7`, and how to trigger the paywall.

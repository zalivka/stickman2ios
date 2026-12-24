# iOS 1.7 monetization — open concerns

Companion to [Monetization Plan v2](monies.md). Reviewed 2026-12-24 against the uncommitted iOS changes on top of `a846077`. This is a static review, not a record of reproduced runtime failures. File paths are relative to the iOS repo.

**Release recommendation:** Resolve the P1 items before rollout. Decide what existing users retain before finalizing paywall copy. Do not treat more paywall impressions as evidence of higher revenue.

- **P1:** Incorrect restrictions or a blocked operation with no reliable recovery.
- **P2:** User-facing friction, quota inconsistencies, policy decisions or measurement gaps.
- **P3:** Follow-up improvements.

## P1 — release risks

### M01 · Returning users can see new-install limits during verification

**Confirmed ordering; impact depends on timing.** `Shared/Model/Records.swift:52–78` records the current version and starts a detached `AppTransaction` lookup. `at_elements/App/at_elementsApp.swift:99–113` processes pending imports after manifest startup, without waiting for cohort resolution.

On a 1.7 reinstall, an original 1.6 user can be blocked on a fourth pack before verification completes. A failed lookup has no same-session retry in `Records`. Success updates defaults and analytics, but the quota views do not directly observe that change.

**Action:** Distinguish unresolved from confirmed new. Keep normal editing available. When the difference between cohorts matters, resolve eligibility before showing a restrictive paywall. Define an explicit offline/retry path and refresh visible quotas when eligibility changes.

**Acceptance:** A returning user with delayed verification does not see a false 3-pack restriction. A confirmed new user still hits the cap. A failed lookup can recover without restarting the app.

**StoreKit detail:** [Apple documents `originalAppVersion`](https://developer.apple.com/documentation/storekit/apptransaction/originalappversion) as the original `CFBundleVersion` on iOS. The integer cutoff is appropriate for builds numbered through `11`. Sandbox returns `"1.0"`, which `Int` cannot parse. A debug override demonstrates the UI, not production reinstall recovery.

### M02 · Unreadable packs consume slots but cannot be deleted in Settings

**Confirmed inventory mismatch.** `Shared/Loaders/InstalledPacks.swift:72–86` counts archive files. `Shared/Manifest/Manifest.swift:135–150` skips unreadable archives. `Shared/UI/AppSettingsSheet.swift:760–776` lists only loaded packs and requires a `Pack` to delete one.

Two valid archives plus one unreadable archive can produce `2 / 3 FREE` in the manager while the next import is blocked at `3 / 3`. The user cannot reclaim the broken archive's slot there.

**Action:** Use the same archive inventory for enforcement, counters and management. Add loaded metadata when available. Show unreadable archives by filename with a delete action; never silently remove user files.

**Acceptance:** All three slots are accounted for. Removing the unreadable file frees one slot, and updating an existing pack remains possible at capacity.

### M03 · Switching directly between sheets may lose the paywall

**Runtime risk, not reproduced.** The following flows dismiss a sheet and request a sibling paywall in the same state update:

- Project save: `at_elements/Screens/SceneEditorScreen.swift:577–591, 2046–2052`.
- Item copy: `at_elements/Screens/CustomItemsListScreen.swift:90–96, 248–254`.
- Installed Packs → Unlock Pro: `Shared/UI/AppSettingsSheet.swift:74–93`.

If presentation fails, the original dialog is gone and the user has no explanation. External imports also present from the app root; check what happens when another modal is already open. Both import consumers discard `fallbackMessage`.

**Action:** Prefer presenting from the active sheet so the draft survives. Otherwise sequence the transition through `onDismiss`. Give blocked imports a visible explanation if the paywall cannot be presented.

**Acceptance:** Each path opens exactly one paywall on iPhone and iPad. Dismissing it leaves the user's work intact. Check external imports with an editor or Settings already presented.

## P2 — policy and user experience

### M04 · The paywall omits the actual restriction

**Plan gap (§§3, 5).** `Shared/UI/PaywallSheet.swift:6–35, 76–85, 121–132, 239–245` receives counts but renders a generic heading and highlighted comparison row. The intermediate alerts that explained the failure are gone.

**Action:** Show the actual usage, limit and available free recovery action. Examples:

- “Your cartoon has 84 keyframes. Free export supports up to 30.”
- “All 3 cartoon slots are in use. Overwrite a saved cartoon or unlock unlimited saves.”
- “All 3 pack slots are in use. Remove a pack in Settings or unlock unlimited imports.”

**Acceptance:** Use the active cohort's values. Distinguish a last-slot warning from a hard block and handle users already above quota, such as `8 / 3` after a refund.

### M05 · Grandfathering conflicts with removing partial export

**Product decision (§1 vs §5).** `at_elements/Screens/SceneEditorScreen.swift:2133–2150` removes partial export for both cohorts. A returning user with 80 keyframes previously could export the first 50; now the whole operation is blocked.

**Recommendation:** Keep direct paywall presentation, but offer “Export first 50 keyframes” as a secondary action for early adopters. If the restriction is intentional, narrow the grandfathering promise in `monies.md`. Do not trim the user's original scene.

### M06 · Unlimited early imports still consume creation capacity

**Copy mismatch, not a deviation from §2.** `Shared/Loaders/CustomItems.swift:105–111` counts all custom items. `Shared/UI/PaywallSheet.swift:125–128` describes the allowance as “Items you create.” Someone with 12 imports and no original items can be blocked on their first creation.

**Action:** Explain that imports remain unlimited but creation requires fewer than six stored items. If six independent creation slots are intended, change the accounting policy first. Existing items must remain usable and overwritable.

### M07 · Successful checkout does not resume the blocked action

**Confirmed flow.** `Shared/UI/PaywallSheet.swift:375–401` dismisses after purchase or restoration. Export, save, copy and external import do not automatically continue.

**Action:** Preserve save/copy drafts and resume export after verified unlock. For external imports, retain a valid source or explain how to retry; do not assume a security-scoped URL remains usable. Never resume on pending approval, cancellation or failure. Avoid repeating a destructive overwrite without confirmation.

## P2 — quota correctness

### M08 · Item import checks a different path from the write

**Pre-existing issue affecting the new cap.** `Shared/Loaders/CustomItems.swift:96–111` replaces spaces with underscores during the overwrite check. `Shared/Loaders/IncomingItem.swift:44–54, 96–105` installs using the raw incoming name.

At capacity, an incoming name of `Red Cat` can match `Red_Cat.ati` during the check but create `Red Cat.ati` on disk. Conversely, a real overwrite of `Red Cat.ati` can be rejected.

**Action:** Resolve the destination once, then check and install at that exact URL. Preserve existing filenames. At capacity, only an actual overwrite should succeed.

### M09 · Concurrent imports can compete for the last slot

**Runtime risk, not reproduced.** `Shared/Loaders/IncomingScene.swift:55–62`, `IncomingItem.swift:48–55` and `IncomingPack.swift:81–89` separate quota checks from writes. Two overlapping operations may both observe the last slot as available.

**Action:** Serialize quota checking and installation per inventory, or reserve the destination until installation succeeds or fails. With two slots used and two distinct imports arriving together, only one should consume the third slot.

## StoreKit and analytics

### M10 · P2 · Sources conflate voluntary upgrades and hard blocks

`Shared/UI/PaywallSheet.swift:39–59` maps the Installed Packs upgrade button to `pack_limit_import`. Last-item warnings share sources with blocked saves and copies. This makes conversion by entry point ambiguous.

**Action:** Distinguish `installed_packs_settings`, `last_item_slot_save` and `last_item_slot_copy` from actual limit hits. Carry the same source through checkout and update `doc/analytics_events.md`. For M01, distinguish unresolved cohort events from confirmed new installs; refreshing super-properties does not rewrite earlier events.

### M11 · P2 · Pending approval is not a conversion

`Shared/UI/PaywallSheet.swift:381–401` routes both `.pending` and `.purchased` through `finish()`, setting `didConvert = true` and suppressing dismissal analytics. This does **not** grant PRO or emit a verified purchase by itself.

**Action:** Track pending, purchased, restored and dismissed separately. Count a delayed approval only when StoreKit verifies the entitlement. Do not count a restore as new revenue.

### M12 · P2 · Original purchase failure cause is still unknown

`Shared/Billing/Purchases.swift:55–80, 95–200` adds failure categories and scene-based confirmation. The earlier generic `error` events do not establish that window selection caused the failures.

**Action:** Compare verified purchases per checkout start and failure reasons by storefront, iOS version and source. Separate product-loading failures from purchase attempts, cancellations and pending approvals. Treat `purchase(confirmIn:)` as a proposed improvement, not a proven fix.

### M13 · P3 · Cancellation has two UI outcomes

`Shared/Billing/Purchases.swift:149–156, 166–185, 244–249` returns `.cancelled` for the normal result but `.failed("Purchase cancelled.")` for a thrown `StoreKitError.userCancelled`. Map both to `.cancelled` so neither produces an error toast.

### M14 · P3 · Launch-price wording has no end condition

`Shared/UI/PaywallSheet.swift:303–305` shows “Special launch price” whenever a product loads. Remove the claim unless there is a defined promotion and a way to end it. Keep the localized StoreKit price and one-time purchase disclosure.

### M15 · P3 · Pack management is hard to discover in the chooser

`Shared/UI/ItemChooserPanel.swift:293–305` still relies on long-press deletion. Add a visible “Manage” action beside the quota that opens the existing Installed Packs screen rather than duplicating deletion logic.

## Release checklist

- [ ] Set both configurations to marketing version `1.7` and a build above `11` (currently `1.6` / `11` in `at_elements.xcodeproj/project.pbxproj:451,470,489,508`). Preserve the historical cutoff of `11`.
- [ ] Verify clean install, upgrade, reinstall and offline recovery separately. Allow clearing the persistent debug override back to automatic detection (`Shared/UI/AppSettingsSheet.swift:164`).
- [ ] Verify new users at 3/4 scenes, items and packs and 30/31 keyframes; returning users at 6/7 scenes and items, unlimited imports and 50/51 keyframes.
- [ ] Verify users above quota after a refund can still open, edit, overwrite, share and delete existing content. Confirm same-name pack updates do not require a free slot.
- [ ] Check checkout success, cancellation, pending approval, delayed approval, restore, revocation and unavailable pricing. Verify no purchase prompt is shown to a confirmed PRO user.
- [ ] Confirm each blocked action produces a visible explanation and an attributable analytics event. Resolve M05 explicitly before describing existing-user benefits.

## How to judge the rollout

The historical sample in [monies.md §0](monies.md) reports 594 installs, 151 paywall viewers, 35 checkout starts and 8 purchases. That is 1.35% purchases per install and 22.9% purchases per checkout start. The 27 starts without a recorded purchase are **not** necessarily StoreKit errors. The baseline has not been independently re-queried for this review.

Use **revenue per install** as the primary outcome. Track first successful save/export, D1/D7 retention, paywall reach, checkout starts per viewer, verified purchases per start and purchases per install. Compare equivalent observation windows and storefronts. Returning users and new installs differ in tenure, so their conversion difference alone cannot establish the effect of tighter limits. Changing quotas, paywall copy, entry points and checkout together makes individual effects difficult to attribute.

# iOS 1.7 monetization — open concerns

Companion to [Monetization Plan v2](monies.md). Reviewed 2026-12-24 against the uncommitted iOS changes on top of `a846077`. This is a static review, not a record of reproduced runtime failures. File paths are relative to the iOS repo.

**Release recommendation:** Resolve the P1 items before rollout. Decide what existing users retain before finalizing paywall copy. Do not treat more paywall impressions as evidence of higher revenue.

- **P1:** Incorrect restrictions or a blocked operation with no reliable recovery.
- **P2:** User-facing friction, quota inconsistencies, policy decisions or measurement gaps.
- **P3:** Follow-up improvements.

**M01 closed by policy:** Updates retain the locally recorded first launch version. Clean reinstalls start fresh. PRO restoration is independent of free limits.

## P1 — implemented, awaiting device verification

### M02 · Unreadable packs in Settings

Settings now lists the same `InstalledPacks.archives()` entries used for quota enforcement. Missing manifest metadata falls back to the filename and a load error. Deletion requires confirmation and targets the selected archive.

- [ ] Install two valid archives and one unreadable archive. Confirm both counters show `3 / 3`, update an existing pack at capacity, then delete the unreadable file and confirm a new import fits.

### M03 · Paywall presentation

Save, Copy and Installed Packs present their own paywalls without dismissing the underlying sheet. Imports use the originating window's active presenter and retain the limit message as a fallback.

- [ ] On iPhone and iPad, verify each action opens one paywall. Cancel and check both drafts, the last-slot alerts and the pack list. Check imports from the file picker and external URLs with an editor or Settings open, including a blocked presentation.

## P2 — policy and user experience

### M04 · Implemented — paywall shows the active restriction

`PaywallSheet` shows a one-line callout for limit triggers with exact counts (`used / max`, `sceneFrames` vs `maxFreeFrames`), over-quota wording when `used > max`, an amber warning for `.lastProjectSlot(max:)`, and the free recovery action. Voluntary opens show no callout.

- [ ] Verify on iPhone and iPad landscape: export > 30 keyframes, scene/item/pack cap at `3 / 3`, over-quota (`> max`), early-adopter `lastProjectSlot(max: 6)`, and voluntary opens.

### M05 · Closed — unlimited export length for early adopters

Pre-1.7 installs export the entire scene without a length paywall or `export_limit_hit` event. The free ending logo remains. New free installs retain the 30-keyframe cap.

### M06 · Six custom-item slots with unlimited imports for early adopters

Pre-1.7 installs can import any number of `.ati` files. Creating or copying requires fewer than six stored items, including imports. New free installs share three slots across all three actions. Overwrites do not consume a slot.

## P2 — quota correctness · implemented, awaiting device verification

### M08 · Item import checks the exact write destination

`IncomingItem` resolves the incoming name once with `CustomItems.file(systemName:)` and uses that URL for both the overwrite check and installation. Existing filenames are unchanged.

- [ ] At the new-user cap with only `Red_Cat.ati` present for this name, import `Red Cat` and confirm it is blocked. With `Red Cat.ati` present instead, confirm the import overwrites it without consuming another slot.

### M09 · Concurrent imports share a queue per inventory

`IncomingFile` queues imports from Settings and external URLs separately for scenes, items and packs. Each import finishes or throws before the next import of that type checks quota.

- [ ] For each inventory at `2 / 3`, start two distinct valid imports together. Confirm one succeeds and the other reports `3 / 3`. Repeat with a failed first install and confirm the second can use the remaining slot.

## StoreKit and analytics

### M10 · Implemented — distinct Installed Packs source

`PaywallTrigger.packLimit(used:max:origin:)` maps the Settings → Installed Packs button (`origin: "settings"`) to `installed_packs_settings` and blocked imports (`origin: "import"`) to `pack_limit_import`. The same `source` flows through `paywall_shown`, `paywall_dismissed`, `purchase_started`, `purchased`, `purchase_pending`, `purchase_canceled`, `purchase_failed` and `purchase_restored`. Updated `doc/analytics_events.md`.

### M11 · Implemented — separate pending, purchased, restored and dismissed outcomes

`PaywallSheet` replaces `didConvert` with an explicit `outcome` (`dismissed`, `purchased`, `restored`, `pending`) recorded on `paywall_dismissed`. `Purchases` emits `purchase_pending` instead of `purchase_failed`, never grants PRO on pending approval, only emits `purchased` on StoreKit verification (including delayed approvals via `Transaction.updates`), and keeps `purchase_restored` separate from new revenue.

### M12 · Implemented — separated load failures, attempts, cancellations and pending

`Purchases.purchase(source:)` now requires a loaded `Product` before emitting `purchase_started` (load failures stay on `product_load_failed`), and separates `purchase_canceled` and `purchase_pending` from technical `purchase_failed` errors. `purchase(confirmIn:)` remains a proposed improvement to evaluate once release telemetry arrives by storefront, iOS version and source.

### M13 · Implemented — unified StoreKit cancellation handling

`Purchases.purchase(source:)` catches `StoreKitError.userCancelled` before generic errors, emitting `purchase_canceled` and returning `.cancelled` so neither cancellation path shows an error toast.

### M14 · Closed — One-time PRO Unlock

Version 1.7 shows “One-time PRO unlock” with the localized StoreKit price and one-time purchase disclosure. When subscriptions replace the offer, preserve existing purchasers’ access to the PRO features they bought.

## Release checklist

- [x] Set both configurations to marketing version `1.7` and build `12` (`at_elements.xcodeproj/project.pbxproj:451,470,489,508`).
- [ ] Verify offline that a 1.6 upgrade retains the old limits and a clean 1.7 reinstall gets the new limits. Allow clearing the persistent debug override back to automatic detection (`Shared/UI/AppSettingsSheet.swift:164`).
- [ ] Verify new users at 3/4 scenes, items and packs and 30/31 keyframes; returning users at 6/7 scenes, creation and copying at 5/6 stored items, blocked creation and copying but successful overwrites and further imports after 12 `.ati` imports, unlimited pack imports and full export of an 80-keyframe scene with no export-length upsell.
- [ ] Verify users above quota after a refund can still open, edit, overwrite, share and delete existing content. Confirm same-name pack updates do not require a free slot.
- [ ] Check checkout success, cancellation, pending approval, delayed approval, restore, revocation and unavailable pricing. Verify no purchase prompt is shown to a confirmed PRO user.
- [ ] Confirm each blocked action produces a visible explanation and an attributable analytics event.

## How to judge the rollout

The historical sample in [monies.md §0](monies.md) reports 594 installs, 151 paywall viewers, 35 checkout starts and 8 purchases. That is 1.35% purchases per install and 22.9% purchases per checkout start. The 27 starts without a recorded purchase are **not** necessarily StoreKit errors. The baseline has not been independently re-queried for this review.

Use **revenue per install** as the primary outcome. Track first successful save/export, D1/D7 retention, paywall reach, checkout starts per viewer, verified purchases per start and purchases per install. Compare equivalent observation windows and storefronts. Returning users and new installs differ in tenure, so their conversion difference alone cannot establish the effect of tighter limits. Changing quotas, paywall copy, entry points and checkout together makes individual effects difficult to attribute.
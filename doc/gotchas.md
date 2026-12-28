# Gotchas

## PictureMove transform order (CG vs Android)

Android `PictureMove.toMatrix` is `setScale` → `postRotate` → `postTranslate`. That is **scale, then rotate, then unscaled translate** (`T * R * S`). Translation is added after scale, in the same units as `x` / `y`.

Core Graphics chaining looks like the same order but is not:

```swift
CGAffineTransform.identity
    .scaledBy(x: scale, y: scale)
    .rotated(by: rotate)
    .translatedBy(x: x, y: y)
```

`scaledBy` then `translatedBy` is **translate, then scale**. The translation is multiplied by scale.

Example: camera `1.48 0 20 -200` must mean “zoom 1.48×, then move by `(20, -200)`”. The wrong chain does “move by `(20, -200)`, then zoom 1.48× around the origin”. The inverted editor camera rect sits too far left and down; Play bakes the fit origin through the same mistake.

Correct iOS build (`Shared/Model/PictureMove.swift` `toTransform()`):

```swift
CGAffineTransform(translationX: x, y: y)
    .rotated(by: rotate * .pi / 180)
    .scaledBy(x: scale, y: scale)
```

Same `PictureMove` is used for camera and `bg=`. Do not “fix” this back to `identity.scaledBy.translatedBy`.

## Packed `.ati`

Android extracts every zip entry ending in `.ati`, including `pack/items/name.ati`. Do not require items at the archive root. Match a unit to the entry whose last path component is `ownName.ati`.

## PackAlias on unit names and `attached=`

Native Android packs (`jungle`, `newstickman`, `common`) become dotted ATP ids. `PackAlias` rewrites unit `name=` (`jungle:lance` → `zalivka.jungle:lance`). The slave `attached="jungle:papuas&7"` master name must get the same rewrite or `SlavesRegistry.populate` never finds the master (`demo_lion`).

## Missing frame `bg_name` / `bg`

Older scenes omit `bg_name` and sometimes `bg=`. Android `Frame` defaults to `#ffffff` and identity `PictureMove`. Do not fatal on a missing attr; still fatal on an unknown non-empty `bg_name`. Solid colors are Android `Color.parseColor`: `#rrggbb` or `#aarrggbb` (`demo_faces` uses `#ff202020`). Bitmap backgrounds are `_bgs/<own>.zip` + `bg_name="usermade:<own>"`.

Some demos (`demo_space`, `demo_fight`) still use the pre-`bg_name` layout: root `bg.png` and `bg="1.0 0.0 0.0 0.0"` (that `bg=` is PictureMove, not a color). Android `SceneHelper` wraps the PNG as `usermade:<millis>` and stamps every frame. Do the same on load; do not leave those frames as `#ffffff`.

## Speech bubble is plain text

Android `type="bubble"` draws a 9-patch (`bubble.9.png` / `empty.9.png`) then `StaticLayout` text. iOS has no 9-patch. Load `meta` (URL-decoded JSON) and draw the string only: color, `max(22, 30 - count/4) * scale`, wrap at 150 when `oneLiner` is false. Place at point 1, rotate with the 1→2 edge. Do not bone-stretch `.9.png` to fake a bubble.

Fonts match Android `Fonts.getByName`: `default` is system; bundled keys `roboto/bold`, `roboto/regular`, `graffiti`, `rafale` from `fonts/*.ttf`. Scene zip `fonts/*.ttf|otf` install as custom (key = filename without extension). Unknown font names fatal. User ttf-picker install is not on iOS yet — `roboto/bold` is bundled, not installed.

`common:sign` ships as `zalivka.common` (`PackAlias` `common` → `zalivka.common`). The ATI has `type="bubble"` + meta, no `assets.xml`. Item load must keep type/meta; skip packed bitmaps for bubbles. Empty item `meta=""` is Android `BubbleMeta()` defaults (`text=Text`, black, `font=default`).

## `.atp` packs are unpacked, then Manifest reads the tree

An `.atp` is distribution only. Bump `meta.txt` `version` to publish a new pack. Native `assets/scenes/*` packs are out of scope.

`template.basic` is written flat to `Application Support/at_elements/templates`: each `items/<sname>.ati` becomes `<sname>.atp`, plus the pack `meta.txt` (`version` lives there). `AssetTemplates.prepare` runs before the manifest reload. A different version, or a different set of item names, deletes that directory and writes the files again. Same version and the same names keep the files. Template loads read `<sname>.atp` from there. Other packs are still read from the bundle zip.

`Manifest` is a serial queue. `schedule(task, then:)` enqueues both jobs together so nothing interleaves. Two separate `await`s are not a chain. Call `requestReload()` on app start (not from the widget). `reloadPack` / `reloadAll` only run inside `schedule`.

Insert queries one pack at a time (`Query(packName)`). Do not mix `common` or custom `@` into every pack the way Android `Query.setPacks` does.

Android `PACK_CUSTOM_ITEMS` is `@`: not an `.atp`. `ReloadCustomPackTask` lists `*.ati` in the customs directory (skip `~`). The chooser tile is `~custom_agg` (“Custom items”, `angry_cat`). iOS registers `@` itself as that pack and lists those files. `itemZip` reads the `.ati` file; `UnitAssets.atiEntryName` for `@` is `name.ati`. Reload on app start and on `.customItemsDidChange`.

Missing `fullname=` is Android’s paid lock. iOS has no IAP: every manifest item with an `.ati` is usable (`fullname` is always `pack:sname`). Do not hide or refuse insert for a missing XML `fullname`. Android chooser also lists locked items; it only skips `readOnly`. `super.pack` is the pack that actually omits `fullname` (49 of 52). Other bundled packs already stamp `fullname` on every item. Extra `.ati` files not listed in `manifest.xml` (`vk.gr1` / `vk.gr2`) stay out, same as Android.

## A 4× retraced unit is drawn at the scene scale

A bone redrawn by `flat.py item` is a 4× bitmap. Playback multiplies that bitmap by the scene unit `scale` (`xOffset * unit.scale`). `meta.txt` `scale` only sizes a newly dropped rest pose. Divide the scene scale by 4 as well, or the part is four times too big. A bubble (`common:sign`) has no bitmap; leave its scale. Steps and the offset formula are in [flat-item-scene.md](flat-item-scene.md).

## Bone frames share a bitmap id

Frames of one bone are one gallery bone only when the files are `bm_<id>_state_<n>.png` and they share `<id>`. `<n>` is the frame. Set `<edgeAsset state>` to the same number: iOS playback reads the attribute, Android does not. Android `Utils.BM_NAME_PATTERN` (`bm_(\\d+)_state_(\\d+).png` in `LoadAssetsRepositoryImpl`) takes the bone id and the frame from the filename. iOS `galleryBones` groups that pattern and shows the lowest state. `sun_0.png`, `sun_1.png`, and `sun_2.png` were three bones. The sun item is `bm_1_state_0.png`, `bm_1_state_1.png`, `bm_1_state_2.png`.

## Unit alpha can be > 1

Scene XML stores `alpha` as a raw float. Android parses it as-is (`demo_camera` has `@:Чёрный_СтикМан#2` at `1.08`). Draw only applies a transparency layer when `alpha < 1`, so values at or above 1 are opaque. Do not reject `alpha > 1` on load. Still fatal on `alpha < 0`.

## Slow physical-device launch with Xcode

If Xcode spends several seconds on **Waiting to attach**, followed by another delay before the first `App.init` log, the app is not causing that delay. Xcode is starting `debugserver`, connecting LLDB to the device, loading symbols and preparing breakpoints before application code runs.

For fast UI iteration, open **Product → Scheme → Edit Scheme → Run → Info** and uncheck **Debug executable**. The app then launches without LLDB; `print` / unified logging still works, but breakpoints, variable inspection, debugger commands, memory graph and view hierarchy debugging do not. Re-enable it when interactive debugging is needed.

## Local StoreKit Testing returns zero products

Symptom: `Product.products(for: ["zalivka.animation.pro"])` returns an empty array and logs `[Purchases] loadProduct fetched 0 products: []` on iOS 26 simulators and devices. The same project can work on another OS version. This is not necessarily a product-ID mismatch, an App Store Connect problem, or a failure in `Purchases.swift`.

The working local configuration is [StoreKitConfig.storekit](../docs/StoreKitConfig.storekit). Its product is a `NonConsumable` with product ID `zalivka.animation.pro`. Keep the settings minimal:

```json
"settings": {
  "_applicationInternalID": "0",
  "_developerTeamID": "",
  "_failTransactionsEnabled": false,
  "_locale": "en_US",
  "_storefront": "USA",
  "_storeKitErrors": []
}
```

The file also has a local `identifier`, empty `nonRenewingSubscriptions` and `subscriptionGroups`, and version `4.0`. It omits `appName` and `appPolicies`. The product retains its display price, localization, reference name, family-sharing flag, and product `internalID`.

The failing variant contained the populated `_storeKitErrors` array (Load Products, Purchase, Verification, and the other disabled error entries), `appPolicies`, real-looking application/team identifiers, and App Store metadata. Changing only `_applicationInternalID` to `"0"` and `_developerTeamID` to `""` did **not** fix it. The exact individual incompatible field was not isolated; do not claim that the identifiers alone are the fix.

Verified experiment on the same iOS 26 simulator: deploying the full variant produced zero products, while deploying the minimal variant without changing `Purchases.swift`, the bundle ID, or the product ID produced `[Purchases] loadProduct fetched 1 products: ["zalivka.animation.pro ($9.98)"]`.

Xcode may deploy the configuration as a **directory** at `.../Documents/Persistence/Octane/zalivka.animation/Configuration.storekit`, with the JSON at `Configuration.storekit/Configuration.storekit`. Do not flatten that directory merely because `ASOctaneSupportXPCService` reports an error decoding the outer path: the minimal JSON also worked in this nested layout. The configuration contents were the deciding difference in this failure.

The local scheme selects the file through `StoreKitConfigurationFileReference` in `at_elements.xcodeproj/xcshareddata/xcschemes/at_elements.xcscheme`. After editing the JSON, run through that scheme so Xcode redeploys it; restarting only the app does not replace an already deployed bad configuration. `"0"` and `""` are local-testing placeholders only. They do not change the App Store Connect product or production StoreKit behavior.

## Two-finger gestures across separate `UIViewRepresentable`s

The skeleton editor needs one finger holding **New** (`HoldTouchPad` in `Shared/UI/SkeletonToolsPanel.swift`) while a second finger drags a bone out of a node on the canvas (`SkeletonTouchOverlay` in `Shared/UI/SkeletonCanvas.swift`). Three separate traps, all of which look like "the button is ignoring me":

**Never set `isExclusiveTouch` on the hold view.** It does not mean "this view keeps its own touch"; it means no other view in the window receives touches while this one tracks. Holding New then silently killed every canvas touch, so dragging did nothing at all.

**Do not track the hold with raw `touchesBegan`.** Touches reach a representable's `UIView` only after SwiftUI's recognizers on the hosting view finish arbitrating, which is a clearly perceptible delay. Use a `UILongPressGestureRecognizer` with `minimumPressDuration = 0`, `delaysTouchesBegan = false`, `delaysTouchesEnded = false`, `cancelsTouchesInView = false`. Zero duration enters `.began` on touch-down, ahead of that arbitration. Set `allowableMovement = .greatestFiniteMagnitude` or a thumb sliding a few points fails the gesture and drops hold mode mid-drag. The delegate must return `true` from `shouldRecognizeSimultaneouslyWith` so the canvas keeps its own recognizers.

**A clear representable is invisible to hit-testing.** Give the hold view a tiny `backgroundColor` alpha (0.01) and override `hitTest` to return `self` inside `bounds`; a `.background` modifier is not enough, the pad has to overlay the button's visuals directly. Without this the hold fires only sometimes.

Shared editor state (hold mode, selected point) lives in `SkeletonEditSession`, a class. Touch callbacks fire outside the SwiftUI update cycle, so a value type snapshotted into a closure reads stale.

## Frame next/prev: SwiftUI tap + long-press, then UIButton overflow

`DualNavigationChrome` next/prev must do Android's `ImageButton` pair: tap = one frame, long-press = page jump. Stacking `.onTapGesture` and `.onLongPressGesture` on the same SwiftUI view makes taps miss. The long-press `pressing:` callback claims the touch; a release before 0.35s fires neither tap nor long-press.

Use a `UIButton` (`touchUpInside` + `UILongPressGestureRecognizer`). Property is `minimumPressDuration`, not SwiftUI's `minimumDuration`. If the long-press begins, swallow the following `touchUpInside` so you do not also step one frame. Default `cancelsTouchesInView` cancels UIButton tracking, so that `touchUpInside` often never comes — clear the swallow flag on `.ended` / `.cancelled` / `.failed` or the *next* tap is eaten. Long-press also fires `UIImpactFeedbackGenerator` (medium).

Last-frame Next is Android `MainEditor.onNextFramePressed`: clone the last frame (`Scene.addFrame` when `isEnd()`), then flash a shrinking `#91cbff` ring on the new seek-bar dot. Camera/bg screens omit `onNextAtEnd` and stay put.

Do not compute page size from a `PreferenceKey` height sitting in DualNavigationChrome `@State`. That starts at 0 → `windowSize` 1, and the UIButton coordinator can keep that first long-press closure, so a hold only steps one frame while the bar is showing 1–20. Store Android `WINDOW_SIZE` on `SeekFramesPageWindow` from the bar’s laid-out height; long-press reads `pageWindow.size` at fire time (page 1–20 → frame 21). Last page: jump to the last frame, never clone — that is tap-only. Clear the swallow flag on the next run-loop turn so a leftover hold cannot eat the next tap, and a same-press `touchUpInside` cannot add a frame.

Do not put that `UIButton` in a 60×60 SwiftUI frame and `setImage` the chrome PNG at `UIScreen.main.scale`. `UIViewRepresentable` does not clip; the button's intrinsic size is the image in points and the artwork paints over `SeekFramesBar`. Size the `UIImage` so it displays at `barWidth / 1.5` (40pt), keep the control in the original 40+8+8 slot, and `clipsToBounds`.

## Pushing `.ati` files to the device app_customs directory

Android custom items live in `/data/data/com.zalivka.animation2/app_customs/` (`getDir("customs", MODE_PRIVATE)`), not in shared storage. `adb shell ls` there returns `Permission denied` as `shell` (uid 2000); only `run-as com.zalivka.animation2 ...` works, and only for the integer-authority build (`com.zalivka.animation2` is debuggable; `com.zalivka.animation` is not — `run-as` fails with `package not debuggable`). `adb push` to `/sdcard/` also fails: `run-as` cannot read shared storage (`/sdcard` and `/storage/emulated/0` are both `Permission denied` under `run-as`). The working bridge is `/data/local/tmp/`:

```sh
adb push New‗Year's‗Zombie_reference.ati /data/local/tmp/zombie_reference.ati
run-as com.zalivka.animation2 cp /data/local/tmp/zombie_reference.ati app_customs/
run-as com.zalivka.animation2 ls app_customs/
```

Filenames with `'` (apostrophe) and Unicode like `‗` (U+2017, UTF-8 `e2 80 97`) break three layers of shell quoting (local `zsh` → `adb shell` → `run-as` → `cp`): `New‗Year's‗Zombie_reference.ati` cannot be typed verbatim in `run-as cp` (every nesting variant ends in `/system/bin/sh: no closing quote`). Push to `/data/local/tmp/` with an ASCII filename, `run-as cp` into `app_customs/` with an ASCII name, then recreate the exact Unicode name: `echo TmV34oCXWWVhcidz4oCXWm9tYmllX3JlZmVyZW5jZS5hdGk= | base64 -d` is the filename bytes; `run-as com.zalivka.animation2 cp app_customs/Zombie_reference.ati "$(cat /data/local/tmp/dstname)"` (overwriting a placeholder) or `mv` from the data root into `app_customs/`, then `rm` the ASCII duplicates. Verify with `run-as com.zalivka.animation2 md5sum app_customs/*.ati` (md5 must match local).

## iPad pinch zoom on the skeleton canvas

`SkeletonCanvas` stores the pinch layout against one size and draws with another. `resolvedLayout` keeps the stored layout only when those sizes match; otherwise it fits the scene again. Hit testing asks with the stored size, so it uses the zoomed layout. The picture stays fitted. Taps then miss the points you can see.

On iPhone, and in the Animation Editor, the `GeometryReader` box and the `Canvas` size are the same rectangle, so the zoom shows. On iPad the Skeleton Editor canvas is inset from that reader by the safe area. The sizes differ, the draw throws the pinch away, and only the hit targets move.

Pin the canvas to the reader: `.frame(width: proxy.size.width, height: proxy.size.height)`. Draw, hit-test, and pinch then share one box. Compare sizes with a 1pt tolerance (`sizesMatch`); a sub-point mismatch on iPad is enough to drop the zoom. Do not add a second `GeometryReader` inside the overlay to remeasure the canvas.

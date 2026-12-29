# Full-body inverse kinematics (FBIK) for Stickman

**Status: design proposal, not implemented.** This is a follow-up to Android FABRIK parity on iOS, not a requirement for that port.

Pin both feet and drag a hand toward a high shelf. A small adjustment should mostly move the arm. As the hand reaches farther, the torso can lean, the pelvis can shift, and both knees can adjust. Neither foot should slide. If the shelf is out of reach, the hand should fall short rather than stretch the bones or pull a foot off the ground.

The goal is to help an animator pose a character, not simulate balance, gravity or muscle forces.

## A pin is not a Stop

Android's `UPoint.findKinematicAnchor()` walks up the parent chain. A Start anchors the chain. A Stop can itself be dragged, but prevents descendants from pulling through it. `Fabrik.solve()` keeps one anchor stationary. Marking both feet as Stops cannot make a hand pull on them: neither foot is an ancestor of the hand.

Keep three concepts separate:

- **Structural base:** the single root used by the file format, transforms and attachments. Never reparent the rig to pose it.
- **Authored IK rules:** `kinstart`, `kinstop` and `fixed` retain their existing meanings for ordinary editing. The scene's all-bones setting is not a list of pins.
- **Pose pins:** temporary scene-space targets for specific joints of one unit instance. During a pinned solve the structural base can move. It stays put only if constrained, for example by an explicit pelvis pin.

## Proposed touch workflow

1. Select a character, activate **Pin**, then tap the two feet. Mark each pin with a distinct outline and pin symbol, not color alone.
2. Leave Pin mode. The markers remain visible. Drag a hand, the head or the pelvis with the normal pose gesture.
3. Drag a pinned foot directly to move its target while the other foot stays planted. On release, keep the pin at the achieved position, not at an unreachable finger location.
4. Tap a joint in Pin mode to unpin it, or use **Clear Pins**. Removing pins must not change the pose.

With no pins, use ordinary editing. One pin gives a single movable path with an arbitrary anchor. Two or more pins require resolving shared joints together. Don't ask the user to select a solver.

A point pin holds position, not orientation. An ankle can stay in place while the shoe rotates. For a rig with an ankle and toe, pin both to hold the sole flat. A separate orientation control can wait until there is a demonstrated need.

**First prototype:** keep pins across successive drags on the same frame and instance. Clear them when changing frame or selection. Undo restores the pose and refreshes any retained targets from the restored joints. Cancelling a gesture restores its starting pose and pins. Save only the resulting ordinary point coordinates. Pins do not affect other numbered instances, playback or export. In particular, planting a foot in two keyframes does not guarantee a planted foot between them; that would require a separate interpolation feature.

## How to make the drag predictable

- **Preserve the pose at touch-down.** Keep it as the reference throughout the drag. The previous solution can seed the next calculation, but must not replace the reference on every move. Returning the finger should restore the starting pose without accumulated drift.
- **Prefer local motion.** For a wrist drag, make it easier to change the elbow than to shift the pelvis. Increase resistance gradually with distance along the skeleton, not screen distance. Avoid a hard switch when the arm reaches full extension.
- **Remember which way joints bend.** In 2D, the sign of the cross product of consecutive bone vectors distinguishes the two bends. Near straight, retain the last reliable sign instead of using numerical noise. Let a deliberate elbow or knee drag establish a new preference. A perfectly straight, never-bent custom rig has no anatomical answer; support an explicit bend choice rather than guessing from point IDs.
- **Use stiffness before extra limits.** A preference resists a change but yields when needed. Keep authored angular limits where present. Don't impose humanoid limits on a tail, tentacle or machine.
- **Keep unrelated branches intact.** The other arm follows its shoulder, and a hat follows the head. They should not independently bend to help the hand reach farther.
- **Prioritize planted contacts and bone lengths over the finger.** A missed target is acceptable. A sliding foot, a stretched shin or a sudden knee reversal is not. Pinning should not silently activate the stretch tool.

## Solver proposal

Keep single-chain FABRIK for ordinary IK. Prototype a **position-based constraint solver** for pins. Reversing a chain works for one foot, but solving left and right legs independently lets the second solve undo the first at their shared pelvis. Multi-chain FABRIK is a viable alternative if it handles shared joints and pose preferences more predictably.

1. Snapshot scene-space coordinates, current bone lengths, bend preferences and pin targets at gesture start. Use current lengths so previously stretched bones keep their shape.
2. Traverse the skeleton in both directions without changing `parentId`. Take the union of paths from the grabbed joint to the pins. Include shared joints once. For two feet and a hand, the active structure branches at the pelvis.
3. Hold stationary pins exactly at their targets. Treat the grabbed joint as a reach goal. When dragging a pin, remove its old target from the stationary set for that gesture.
4. Iteratively correct edge lengths, angular constraints and pose preferences across the active structure. Distribute each correction by joint mobility; stationary pins have zero mobility. Alternate traversal order to reduce left/right bias. A bounded iteration count alone does not guarantee a valid pose.
5. Check pin displacement, length error and finite coordinates separately from hand error. If the requested reach cannot be resolved, back off the reach goal toward the last feasible pose. Never publish a partially solved, distorted skeleton. Report invalid input or numerical failure distinctly from an ordinary unreachable target.
6. Transform each inactive branch once using its attachment joint's displacement and the change in orientation of its supporting bone. Update attached units after applying the pose. Commit a single undo operation per completed drag.

For the first experiment use a free, all-bones character. Before shipping, decide how explicit pins interact with authored Stops, invisible fixed joints, an externally attached base and multi-frame selection. Do not silently reinterpret those cases as ordinary free joints.

## iOS integration boundaries

- [StickmanScene.swift](../../Shared/Model/StickmanScene.swift): keep runtime path selection, numerical solving and pose application separate. Preserve the existing point tree. Constructor stretch cleanup is not a runtime path finder.
- [SkeletonCanvas.swift](../../Shared/UI/SkeletonCanvas.swift): handle point hit testing, pin markers, drag targets and cancellation. Keep solver state out of drawing code.
- [SceneEditorScreen.swift](../../at_elements/Screens/SceneEditorScreen.swift): own temporary pins for the selected instance, pose locks, undo and attachment updates. Don't store pins on shared item assets or overwrite the base's `kinstart` flag.

## Prototype before mobile integration

Use a small interactive rig with visible targets, adjustable stiffness and a way to reset the pose. Compare the same drag with ordinary IK and pinned IK. Record maximum pin drift, maximum bone-length error, hand error, return-to-start drift and solve time per pointer update. Normalize geometric errors by rig size so zoom does not change the assessment.

- **Reach and return:** drag a wrist beyond arm reach and back. Look for torso involvement without a sudden snap or residual crouch.
- **Squat:** pin both feet and lower the pelvis. Straighten and repeat. Knees should keep their chosen bend directions.
- **Step:** move one pinned foot while the other stays planted. Release and drag the pelvis again; the moved foot should stay at its new position.
- **Reverse the setup:** pin both hands and pull the pelvis down. This catches assumptions that anchors must be feet or below the base.
- **Asymmetric custom rig:** try unequal limb lengths, a side branch and an attached prop. Reverse point ordering and compare the result to expose solver-order bias.

## References and what to borrow

- **Toon Boom Harmony:** [About Nails](https://docs.toonboom.com/help/harmony-25/premium/cut-out-animation/about-nails.html), [Animating with IK](https://docs.toonboom.com/help/harmony-25/premium/cut-out-animation/animate-inverse-kinematic.html). Closest 2D interaction reference: temporary pins, independent orientation locks and ordinary posing after removal.
- **Unreal Engine:** [How to Tune the Full Body IK Solver](https://dev.epicgames.com/community/learning/tutorials/RByR/unreal-engine-how-to-tune-the-full-body-ik-solver), [IK Rig Solvers](https://dev.epicgames.com/documentation/unreal-engine/ik-rig-solvers-in-unreal-engine). Start with root behavior and excluded bones, then tune chain pull, preferred bends, stiffness and finally limits.
- **MotionBuilder:** [Manipulation modes](https://help.autodesk.com/view/MOBPRO/2017/ENU/?guid=GUID-C388E5C4-F31B-4E6A-B567-046E38F33976), [Pinning](https://help.autodesk.com/view/MOBPRO/2017/ENU/?guid=GUID-07E2CBFB-52CC-4709-A28F-1E16FD9546D4). Preserve a way to make local edits without pulling the whole body.
- **Cascadeur:** [Fixing Tools](https://cascadeur.com/help/tools/animation_tools/fixing_tools), [AutoPosing](https://cascadeur.com/help/tools/animation_tools/autoposing). Make it obvious which controllers drive the pose and which follow it. Its humanoid rig requirements do not transfer to arbitrary Stickman items.
- **Moho:** [Animator discussion on knee reversals](https://lostmarble.net/forum/viewtopic.php?t=35467). A slight initial bend can establish a useful direction; this is practitioner advice, not a guarantee for straight or mirrored rigs.

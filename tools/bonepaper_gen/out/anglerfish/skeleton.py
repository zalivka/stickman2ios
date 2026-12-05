"""Single-source skeleton definitions for anglerfish + separate 4-segment angler rod.

Both SVG previews and future flat/packed .ati rigs import POINTS / EDGES from here
so geometry and skeletons cannot drift.
"""

from __future__ import annotations

W, H = 640, 480

# --- Item 1: Anglerfish body + movable tail & 3 fins (dorsal, pectoral, ventral) ---
# All coordinates in 640x480 world page space (y down).
# Base point 0 sits at the torso center (attachable="slave").
# Point 1 ("head", attachable="master") sits near the brow where the angler rod attaches.
# Tail root (2) and fin roots (4, 6, 8) sit strictly INSIDE the body silhouette so rotating
# them never exposes gaps; connector bones (0->2, 0->4, 0->6, 0->8) have no picture.
FISH_POINTS = {
    0: {"x": 286, "y": 264, "base": True, "attachable": "slave", "label": "body_base"},
    1: {"x": 388, "y": 168, "par": 0, "name": "head", "attachable": "master", "label": "brow_master"},
    # Tail (connector 0->2 fixed, movable tail bone 2->3)
    2: {"x": 162, "y": 262, "par": 0, "fixed": True, "label": "tail_root"},
    3: {"x": 72, "y": 262, "par": 2, "label": "tail_tip"},
    # Dorsal fin (connector 0->4 fixed, movable dorsal bone 4->5)
    4: {"x": 248, "y": 162, "par": 0, "fixed": True, "label": "dorsal_root"},
    5: {"x": 202, "y": 120, "par": 4, "label": "dorsal_tip"},
    # Pectoral side fin (connector 0->6 fixed, movable pectoral bone 6->7)
    6: {"x": 274, "y": 288, "par": 0, "fixed": True, "label": "pectoral_root"},
    7: {"x": 222, "y": 304, "par": 6, "label": "pectoral_tip"},
    # Ventral / anal fin (connector 0->8 fixed, movable ventral bone 8->9)
    8: {"x": 222, "y": 344, "par": 0, "fixed": True, "label": "ventral_root"},
    9: {"x": 182, "y": 374, "par": 8, "label": "ventral_tip"},
}

# (start, end, group_name, weight, states)
# Back-to-front weight order:
#   0: tail, dorsal, ventral (behind body, clipped by body outline)
#   1: body (2 states: 0 = mouth open + eye open, 1 = mouth closed + eye closed)
#   2: pectoral fin (foreground over flank)
FISH_EDGES = [
    (2, 3, "tail", 0, (0,)),
    (4, 5, "dorsal", 0, (0,)),
    (8, 9, "ventral", 0, (0,)),
    (0, 1, "body", 1, (0, 1)),
    (6, 7, "pectoral", 2, (0,)),
]

# --- Item 2: Separate angler rod (4-segment curved illicium + 2-state lure) ---
# Base point 0 sits at the fish brow attach point (388, 168) with attachable="slave"
# so it clips straight onto FISH_POINTS[1] ("brow_master").
# 4 rod segments: 0->1, 1->2, 2->3, 3->4 (lure bulb lives on segment 3->4, states 0=ON, 1=OFF).
ROD_POINTS = {
    0: {"x": 388, "y": 168, "base": True, "attachable": "slave", "label": "rod_base"},
    1: {"x": 406, "y": 114, "par": 0, "label": "rod_1"},
    2: {"x": 456, "y": 86, "par": 1, "label": "rod_2"},
    3: {"x": 510, "y": 112, "par": 2, "label": "rod_3"},
    4: {"x": 530, "y": 184, "par": 3, "label": "lure_tip"},
}

ROD_EDGES = [
    (0, 1, "rod_seg_0", 0, (0,)),
    (1, 2, "rod_seg_1", 0, (0,)),
    (2, 3, "rod_seg_2", 0, (0,)),
    (3, 4, "rod_lure", 1, (0, 1)),
]

#if DEBUG
import SwiftUI

struct UserAdvancement: DynamicProperty {
    @AppStorage("advancement.savedMultiWindowCartoon") var savedMultiWindowCartoon = false
    @AppStorage("advancement.insertedSameItemOnThreeFrames") var insertedSameItemOnThreeFrames = false
    @AppStorage("advancement.usedRangeOperation") var usedRangeOperation = false
    @AppStorage("advancement.navigatedThreeWindows") var navigatedThreeWindows = false
    @AppStorage("advancement.usedMinimapJump") var usedMinimapJump = false

    enum Eligibility: Equatable {
        case waiting(Int)
        case ready
        case suppressed

        init(requires milestones: [Bool], alreadyUsed: Bool) {
            let missing = milestones.filter { !$0 }.count
            self = alreadyUsed ? .suppressed : (missing == 0 ? .ready : .waiting(missing))
        }
    }

    var range: Eligibility {
        Eligibility(requires: [savedMultiWindowCartoon, insertedSameItemOnThreeFrames], alreadyUsed: usedRangeOperation)
    }

    var minimap: Eligibility {
        Eligibility(requires: [navigatedThreeWindows], alreadyUsed: usedMinimapJump)
    }
}
#endif

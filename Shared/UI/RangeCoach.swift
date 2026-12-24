#if DEBUG
import SwiftUI

@Observable final class RangeCoach {
    enum Step {
        case idle, tap, preview, tryIt, drag, insert, exit

        var isDemo: Bool { self == .tap || self == .preview || self == .tryIt }
        var isPractice: Bool { self == .drag || self == .insert || self == .exit }
    }

    var step = Step.idle
    private var lastItem: String?
    private var recentFrames: [Int] = []

    func inserted(item: String, scene: StickmanScene, mode: DualNavigation.Mode) {
        guard mode == .frames else {
            recentFrames.removeAll()
            if step.isPractice { step = .exit }
            return
        }
        cancelDemo()
        if item != lastItem { recentFrames.removeAll() }
        lastItem = item
        let index = scene.currentIndex
        recentFrames.append(scene.frames[index].id)
        guard recentFrames.count == 3 else { return }
        // Compare stable IDs against the current order, not indices saved before edits.
        for stride in [-1, 1] {
            let first = index - 2 * stride
            if scene.frames.indices.contains(first),
               scene.frames[first].id == recentFrames[0],
               scene.frames[index - stride].id == recentFrames[1] {
                recentFrames.removeAll()
                step = .tap
                return
            }
        }
        recentFrames.removeFirst()
    }

    func cancelDemo() {
        if step.isDemo { step = .idle }
    }

    @MainActor func advanceAfterDelay() async {
        let next: Step
        let delay: Duration
        switch step {
        case .idle: return
        case .tap: (delay, next) = (.milliseconds(3200), .preview)
        case .preview: (delay, next) = (.milliseconds(1100), .tryIt)
        case .tryIt: (delay, next) = (.seconds(5), .idle)
        case .drag: (delay, next) = (.seconds(7), .exit)
        case .insert: (delay, next) = (.seconds(4), .exit)
        case .exit: (delay, next) = (.seconds(3), .idle)
        }
        do { try await Task.sleep(for: delay) } catch { return }
        step = next
    }
}

private struct CoachCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .frame(width: 186)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct CoachHand: View {
    var body: some View {
        // Draw relative to the fingertip so the contact point stays anchored.
        Canvas { context, _ in
            context.translateBy(x: 106, y: 17)
            var glove = Path()
            glove.move(to: CGPoint(x: -102, y: 1))
            glove.addQuadCurve(to: CGPoint(x: -88, y: -5), control: CGPoint(x: -96, y: -5))
            glove.addLine(to: CGPoint(x: -5, y: -5))
            glove.addCurve(to: CGPoint(x: -5, y: 5), control1: CGPoint(x: 2, y: -5), control2: CGPoint(x: 2, y: 5))
            glove.addLine(to: CGPoint(x: -70, y: 5))
            for i in 0..<3 {
                let x = CGFloat(-70 - 3 * i)
                let y = CGFloat(5 + 9 * i)
                glove.addCurve(to: CGPoint(x: x - 3, y: y + 9),
                               control1: CGPoint(x: x + 7, y: y), control2: CGPoint(x: x + 6, y: y + 9))
                glove.addLine(to: CGPoint(x: x - 10, y: y + 9))
                if i < 2 { glove.addLine(to: CGPoint(x: x - 3, y: y + 9)) }
            }
            glove.addQuadCurve(to: CGPoint(x: -102, y: 26), control: CGPoint(x: -96, y: 32))
            glove.closeSubpath()
            context.fill(glove, with: .color(.white))
            context.stroke(glove, with: .color(.black), style: StrokeStyle(lineWidth: 2.6, lineJoin: .round))
            let cuff = Path(roundedRect: CGRect(x: -105, y: -1, width: 10, height: 30), cornerRadius: 4)
            context.fill(cuff, with: .color(.white))
            context.stroke(cuff, with: .color(.black), lineWidth: 2.6)
        }
            .frame(width: 110, height: 56)
            .offset(x: -51, y: 11)
            .accessibilityHidden(true)
    }
}

struct RangeTapHint: View {
    let step: RangeCoach.Step
    let index: Int
    @State private var start = Date()

    var body: some View {
        GeometryReader { proxy in
            let size = SeekFramesBar.windowSize(height: proxy.size.height)
            let x = SeekFramesBar.horizontalPad + SeekFramesBar.idleDiameter / 2
            let y = SeekFramesBar.stickY(index: index, windowSize: size) + SeekFramesBar.idleDiameter / 2
            CoachCaption(text: step == .tap ? "Double-tap to add an item to several frames at once." : "Your turn: double-tap the frame bar.")
                .position(x: x - 232, y: y)
            if step == .tap {
                TimelineView(.animation) { tick in
                    let time = tick.date.timeIntervalSince(start).truncatingRemainder(dividingBy: 1.6)
                    let elapsed = time < 0.59 ? time - 0.3 : time - 0.59
                    let ripple = min(1, max(0, elapsed / 0.28))
                    Circle()
                        .stroke(.cyan, lineWidth: 3)
                        .frame(width: 14 + 42 * ripple, height: 14 + 42 * ripple)
                        .opacity(elapsed < 0 ? 0 : 1 - ripple)
                        .position(x: x, y: y)
                }
            }
            CoachHand().position(x: x, y: y)
        }
    }
}

struct GhostRangePreview: View {
    let frameCount: Int
    let index: Int
    @State private var start = Date()

    var body: some View {
        let selection = DualNavigation.defaultRange(current: index, frameCount: frameCount)
        TimelineView(.animation) { tick in
            let progress = min(1, max(0, tick.date.timeIntervalSince(start) / 0.48))
            let low = index - Int((Double(index - selection.lowerBound) * progress).rounded())
            let high = index + Int((Double(selection.upperBound - index) * progress).rounded())
            VerticalRangeBar(frameCount: frameCount, currentIndex: .constant(index), range: .constant(low...high))
                .opacity(min(1, progress * 3))
        }
    }
}

struct RangePracticeHint: View {
    let step: RangeCoach.Step
    let pin: CGPoint
    let count: Int

    var body: some View {
        GeometryReader { proxy in
            let y = min(max(pin.y, 44), max(44, proxy.size.height - 44))
            switch step {
            case .drag:
                CoachCaption(text: "Drag a blue handle to choose the frames.")
                    .position(x: pin.x - 240, y: y)
                CoachHand()
                    .position(x: pin.x - VerticalRangeBar.pinRadius, y: pin.y)
            case .insert:
                CoachCaption(text: count > 1 ? "Insert once to add an item to all \(count) frames." : "Drag a handle to select more frames.")
                    .position(x: pin.x - 148, y: y)
            case .exit:
                CoachCaption(text: "Double-tap the bar again to return to single frames.")
                    .position(x: pin.x - 148, y: y)
            default: EmptyView()
            }
        }
    }
}
#endif

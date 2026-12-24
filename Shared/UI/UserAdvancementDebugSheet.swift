#if DEBUG
import SwiftUI

struct UserAdvancementDebugSheet: View {
    @Environment(\.dismiss) private var dismiss
    private var progress = UserAdvancement()
    @State private var toast: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BackCircleButton { dismiss() }
                Text("User Advancement").font(.headline)
                Spacer()
            }
            .padding()
            SkeletonChrome.bonesAccent.frame(height: 3)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Changes save immediately, even if you cancel Settings. Tips are placeholder toasts.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                    card("Range selection", result: progress.range, tip: "Range tip") {
                        milestone("Saved a cartoon spanning at least 2 frame windows", progress.$savedMultiWindowCartoon)
                        connector("AND")
                        milestone("Manually inserted the same item on 3 consecutive frames", progress.$insertedSameItemOnThreeFrames)
                        connector("UNLESS")
                        milestone("Already performed a range operation", progress.$usedRangeOperation)
                    } reset: {
                        progress.savedMultiWindowCartoon = false
                        progress.insertedSameItemOnThreeFrames = false
                        progress.usedRangeOperation = false
                    }
                    card("Minimap navigation", result: progress.minimap, tip: "Minimap tip") {
                        milestone("Manually visited 3 distinct frame windows in one session", progress.$navigatedThreeWindows)
                        connector("UNLESS")
                        milestone("Already jumped to another window with the minimap", progress.$usedMinimapJump)
                    } reset: {
                        progress.navigatedThreeWindows = false
                        progress.usedMinimapJump = false
                    }
                }
                .padding()
                .padding(.bottom, 48)
            }
        }
        .foregroundStyle(.white)
        .presentationBackground(SkeletonChrome.pane)
        .overlay(alignment: .bottom) {
            if let toast {
                Text("\(toast) · placeholder")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(.black.opacity(0.85), in: Capsule())
                    .padding(.bottom, 12)
                    .allowsHitTesting(false)
            }
        }
        .task(id: toast) {
            guard toast != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            toast = nil
        }
    }

    private func card(_ title: String, result: UserAdvancement.Eligibility, tip: String,
                      @ViewBuilder rows: () -> some View, reset: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button("Reset", action: reset)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Reset \(title)")
            }
            rows()
            Divider().overlay(.white.opacity(0.2))
            Group {
                switch result {
                case .ready:
                    Label("\(tip) ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .suppressed:
                    Label("Suppressed: already used", systemImage: "nosign")
                case .waiting(let count):
                    Label(count == 1 ? "Waiting for 1 milestone" : "Waiting for \(count) milestones", systemImage: "hourglass")
                }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.vertical, 10)
        }
        .padding(.horizontal, 14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        .onChange(of: result) { _, newValue in
            if newValue == .ready {
                toast = tip
            } else if toast == tip {
                toast = nil
            }
        }
    }

    private func connector(_ text: String) -> some View {
        Text(text).font(.caption.bold()).foregroundStyle(.white.opacity(0.6)).padding(.leading, 34)
    }

    private func milestone(_ title: String, _ value: Binding<Bool>) -> some View {
        Button {
            value.wrappedValue.toggle()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: value.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(value.wrappedValue ? Color.green : Color.white.opacity(0.6))
                    .frame(width: 22)
                Text(title).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value.wrappedValue ? "Checked" : "Unchecked")
    }
}
#endif

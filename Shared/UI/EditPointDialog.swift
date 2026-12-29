import SwiftUI

struct EditPointDialog: View {
    private enum Role { case none, kinematic, stop, start }

    let unit: StickmanUnit
    let onApply: (StickmanPoint) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: StickmanPoint
    @State private var tutorial: PointTutorial?

    init(unit: StickmanUnit, point: StickmanPoint, onApply: @escaping (StickmanPoint) -> Void) {
        self.unit = unit
        self.onApply = onApply
        _draft = State(initialValue: point)
    }

    private func choice(_ role: Role, _ title: LocalizedStringKey, hint: LocalizedStringKey? = nil) -> some View {
        let selected = draft.kinematicStart ? Role.start : (draft.kinematicStop ? .stop : (draft.kinematicStartUp ? .kinematic : .none))
        return Button {
            draft.kinematicStart = role == .start
            draft.kinematicStop = role == .stop
            draft.kinematicStartUp = role == .kinematic
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected == role ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected == role ? SkeletonChrome.boneNew : Color.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                    if let hint { Text(hint).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected == role ? .isSelected : [])
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }
                Text("Point Settings")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                Button("Apply") {
                    onApply(draft)
                    dismiss()
                }
                .fontWeight(.semibold)
                .foregroundStyle(SkeletonChrome.boneNew)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            Divider()
            ScrollView {
                VStack(spacing: 12) {
                    label("Attach", lesson: .attachment)
                    Picker("Attach", selection: $draft.attachable) {
                        Text("None").tag(Attachable.none)
                        Text("Master").tag(Attachable.master)
                        if draft.isBase { Text("Slave").tag(Attachable.slave) }
                    }
                    if !draft.isBase {
                        label("Kinematics", lesson: .kinematics)
                        VStack(spacing: 0) {
                            choice(.none, "None")
                            choice(.kinematic, "Kinematic", hint: "Drag this point to bend the chain back toward the base.")
                            choice(.stop, "Stop", hint: "Keep the chain from bending past this point.")
                            choice(.start, "Start (legacy)", hint: "Enable all branches from this point away from the base.")
                        }
                        Toggle("Invisible", isOn: $draft.fixed)
                        let covered = PoseKinematics(unit, context: .skeleton, editing: draft).blocksAuthoredStretch(at: draft.id)
                        Toggle("Stretchable", isOn: covered ? .constant(false) : $draft.stretchable)
                            .disabled(covered)
                            .accessibilityHint(covered ? "Unavailable on a kinematic chain" : "")
                    }
                }
                .pickerStyle(.segmented)
                .tint(SkeletonChrome.boneNew)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .tint(.white)
        .preferredColorScheme(.dark)
        .presentationDetents(draft.isBase ? [.medium, .large] : [.large])
        .presentationBackground(SkeletonChrome.pane)
        .sheet(item: $tutorial) { lesson in
            PointTutorialView(lesson: lesson)
        }
    }

    private func label(_ title: String, lesson: PointTutorial) -> some View {
        HStack {
            Text(title).fontWeight(.medium)
            Spacer()
            Button { tutorial = lesson } label: {
                Text("Help").frame(minWidth: 44, minHeight: 44)
            }
                .accessibilityLabel("\(title) help")
        }
    }
}

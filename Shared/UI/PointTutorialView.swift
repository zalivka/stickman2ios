import SwiftUI
import WebKit

enum PointTutorial: String, Identifiable {
    case attachment = "point_attach"
    case kinematics

    var id: String { rawValue }

    var language: String {
        let preferred = Locale.preferredLanguages.first ?? "en"
        return Locale(identifier: preferred).language.languageCode?.identifier == "ru" ? "ru" : "en"
    }
}

struct PointTutorialView: View {
    let lesson: PointTutorial
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            BackCircleButton { dismiss() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16)
                .padding(.vertical, 6)
            if let errorMessage {
                Text(errorMessage).padding()
                Spacer()
            } else {
                switch lesson {
                case .kinematics:
                    KinematicsTutorial(russian: lesson.language == "ru", errorMessage: $errorMessage)
                case .attachment:
                    AttachmentTutorial(language: lesson.language, errorMessage: $errorMessage)
                }
            }
        }
        .presentationBackground(SkeletonChrome.pane)
    }
}

private struct AttachmentTutorial: UIViewRepresentable {
    let language: String
    @Binding var errorMessage: String?

    func makeCoordinator() -> Coordinator { Coordinator(error: $errorMessage) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        view.navigationDelegate = context.coordinator
        let folder = Bundle.main.bundleURL.appendingPathComponent("tutorials/point_attach/\(language)")
        for name in ["tutorial.html", "master.png", "slave.png", "ms1.png", "ms2.png"] {
            if !FileManager.default.isReadableFile(atPath: folder.appendingPathComponent(name).path) {
                DispatchQueue.main.async { errorMessage = "Missing tutorial resource: point_attach/\(name)" }
                return view
            }
        }
        view.loadFileURL(folder.appendingPathComponent("tutorial.html"), allowingReadAccessTo: folder)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let error: Binding<String?>
        init(error: Binding<String?>) { self.error = error }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError failure: Error) {
            error.wrappedValue = failure.localizedDescription
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError failure: Error) {
            error.wrappedValue = failure.localizedDescription
        }
    }
}

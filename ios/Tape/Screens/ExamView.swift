import SwiftUI
import WebKit

/// A practice test on white paper, the way it looks in class. The solutions stay hidden until
/// you ask for them, one question at a time. Print it or send it from the share button.
struct ExamView: View {
    let exam: Exam
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pal) private var pal
    @State private var web = Paper()
    @State private var pdf: URL?
    @State private var left: Double?
    @State private var started: Date?
    @State private var ready = false

    var body: some View {
        PaperView(paper: web)
            .opacity(ready ? 1 : 0)
            .overlay { if !ready { ProgressView().tint(.black) } }
            .ignoresSafeArea(edges: .bottom)
            .background(Color.white.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 10) {
                    round("xmark", "Close") { dismiss() }
                    Spacer(minLength: 0)
                    Button { Buzz.tap(); started = started == nil ? Date() : nil } label: {
                        TimelineView(.periodic(from: .now, by: 1)) { t in
                            let s = started.map { Double(exam.minutes * 60) - t.date.timeIntervalSince($0) }
                            Text(s.map { $0 > 0 ? IL.clock($0) : "Time’s up" } ?? "Start \(exam.minutes) min").face(.body, .semibold).monospacedDigit().foregroundStyle(.black)
                                .padding(.horizontal, 18).frame(height: 44)
                        }
                    }
                    .glassEffect(.regular.interactive(), in: .capsule)
                    if let pdf { ShareLink(item: pdf) { Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .semibold)).foregroundStyle(.black).frame(width: 44, height: 44) }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Print or share") }
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
            }
            .environment(\.colorScheme, .light)
            .preferredColorScheme(.light)
            .task {
                await web.show(exam)
                withAnimation(.easeOut(duration: 0.2)) { ready = true }
                pdf = await web.pdf(exam.title)
            }
    }
    private func round(_ i: String, _ l: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: i).font(.system(size: 17, weight: .semibold)).foregroundStyle(.black).frame(width: 44, height: 44) }
            .glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(l)
    }
}

@MainActor final class Paper: NSObject, WKNavigationDelegate {
    let view: WKWebView = {
        let c = WKWebViewConfiguration()
        c.dataDetectorTypes = []
        let v = WKWebView(frame: CGRect(x: 0, y: 0, width: 402, height: 800), configuration: c)
        v.isOpaque = false; v.backgroundColor = .white; v.scrollView.backgroundColor = .white
        v.scrollView.showsHorizontalScrollIndicator = false
        return v
    }()
    private var done: CheckedContinuation<Void, Never>?
    func show(_ e: Exam) async {
        view.navigationDelegate = self
        guard let page = Bundle.main.url(forResource: "exam", withExtension: "html", subdirectory: "Paper") ?? Bundle.main.url(forResource: "exam", withExtension: "html") else { return }
        await withCheckedContinuation { c in done = c; view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent()) }
        let j = (try? JSONEncoder().encode(e)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        _ = try? await view.callAsyncJavaScript("show(JSON.parse(j)); await document.fonts.ready;", arguments: ["j": j], contentWorld: .page)
        if UserDefaults.standard.bool(forKey: "solutions") { _ = try? await view.evaluateJavaScript("document.querySelectorAll('details').forEach(d => d.open = true); window.scrollTo(0, \(UserDefaults.standard.integer(forKey: "y")))") }
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { done?.resume(); done = nil }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { done?.resume(); done = nil }
    /// Real A4 pages, to print.
    func pdf(_ name: String) async -> URL? {
        let p = UIPrintPageRenderer()
        p.addPrintFormatter(view.viewPrintFormatter(), startingAtPageAt: 0)
        let paper = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        p.setValue(paper, forKey: "paperRect"); p.setValue(paper.insetBy(dx: 42, dy: 48), forKey: "printableRect")
        let d = NSMutableData()
        UIGraphicsBeginPDFContextToData(d, paper, nil)
        p.prepare(forDrawingPages: NSRange(location: 0, length: max(1, p.numberOfPages)))
        for i in 0..<max(1, p.numberOfPages) { UIGraphicsBeginPDFPage(); p.drawPage(at: i, in: UIGraphicsGetPDFContextBounds()) }
        UIGraphicsEndPDFContext()
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-") + ".pdf")
        return d.write(to: u, atomically: true) ? u : nil
    }
}
private struct PaperView: UIViewRepresentable {
    let paper: Paper
    func makeUIView(context: Context) -> WKWebView { paper.view }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

import PhotosUI
import SwiftUI
import VisionKit

/// Say what you ate, the way you'd say it. Or point the camera at the plate, or at a barcode.
struct EatSheet: View {
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var text = UserDefaults.standard.string(forKey: "eatText") ?? ""
    @State private var camera = false
    @State private var library = false
    @State private var picked: PhotosPickerItem?
    @State private var product: Product?
    @State private var ask = false          // the question before the first photo (only without a camera)
    @FocusState private var focus: Bool

    var body: some View {
        let dk = app.eatDay ?? IL.today, clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TextField("", text: $text, prompt: Text("Two eggs and toast").foregroundStyle(pal.hair), axis: .vertical)
                    .face(.title).lineLimit(1...4).focused($focus).submitLabel(.done)
                    .onSubmit { add(dk) }
                    .onChange(of: text) { _, t in if t.contains("\n") { text = t.replacingOccurrences(of: "\n", with: ""); add(dk) } }
                Text(clean.isEmpty ? dk == IL.today ? "Everything you ate, in your own words." : "For \(IL.whenMid(dk))." : "Tank works out the calories and the protein.")
                    .face(.body).foregroundStyle(pal.dim).contentTransition(.opacity).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                HStack(spacing: 14) {
                    Button("Add") { add(dk) }.buttonStyle(MainButton()).disabled(clean.isEmpty)
                    Button { Buzz.tap(); focus = false; if FoodCamera.works { camera = true } else if app.photos { library = true } else { ask = true } } label: {
                        Image(systemName: "camera").font(.system(size: 19, weight: .medium)).foregroundStyle(pal.ink).frame(width: 56, height: 56)
                    }
                    .glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Camera: your plate, or a barcode")
                }
                .padding(.top, 26)
                let u = clean.isEmpty ? app.usual(5) : app.usual(30).filter { $0.name.lowercased().contains(clean.lowercased()) }.prefix(3).map { $0 }
                if !u.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(u) { b in
                            Button { app.eatAgain(b, on: dk); dismiss() } label: { ValueLine(label: b.name, value: Int(b.kcal ?? 0).formatted()) }.buttonStyle(PressRow())
                        }
                    }
                    .padding(.top, 14)
                }
            }
            .padding(.horizontal, Look.side).padding(.top, 40).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .presentationDetents([.height(330), .large])
        .onAppear { focus = true }
        .photosPicker(isPresented: $library, selection: $picked, matching: .images)
        .onChange(of: picked) { _, p in Task { if let d = try? await p?.loadTransferable(type: Data.self), let i = UIImage(data: d) { photo(i, dk) } } }
        .fullScreenCover(isPresented: $camera) {
            FoodCamera(app: app) { i in camera = false; photo(i, dk) } code: { c in camera = false; Task { await look(c) } } close: { camera = false; focus = true }
        }
        .sheet(isPresented: $ask) { PhotoQuestion(app: app) { yes in ask = false; if yes { library = true } }.sheetLook(pal, app).presentationDetents([.height(330)]) }
        .sheet(item: $product) { p in AmountSheet(product: p) { product = nil; dismiss() }.sheetLook(pal, app) }
    }
    private func add(_ dk: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { dismiss(); return }
        Buzz.firm(); dismiss()
        Task { await app.eat(t, on: dk) }
    }
    private func photo(_ i: UIImage, _ dk: String) {
        dismiss()
        Task { if let d = await Task.detached(operation: { i.small(1100) }).value { await app.eat(photo: d, on: dk) } }
    }
    private func look(_ code: String) async {
        do { product = try await Product.find(code) } catch { app.foodNote = (error as? Supa.Failure)?.message ?? "That barcode isn’t known. Say what it is instead."; dismiss() }
    }
}

extension UIImage {
    /// Small enough to send, big enough to see what's on the plate.
    func small(_ side: CGFloat) -> Data? {
        let k = min(1, side / max(size.width, size.height)), s = CGSize(width: size.width * k, height: size.height * k)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: s, format: f).image { _ in draw(in: CGRect(origin: .zero, size: s)) }.jpegData(compressionQuality: 0.72)
    }
}

// MARK: - a barcode

struct Product: Identifiable {
    let id: String
    let name: String
    let n: [String: JSON]       // in 100 g
    let serving: Double?        // grams
    static func find(_ code: String) async throws -> Product {
        var u = URLComponents(url: Supa.site.appendingPathComponent("api/barcode"), resolvingAgainstBaseURL: false)!
        u.queryItems = [URLQueryItem(name: "code", value: code)]
        guard let (d, _) = try? await URLSession.shared.data(from: u.url!) else { throw Supa.Failure(message: "There’s no connection.") }
        let j = JSON.parse(d)
        guard j?["ok"]?.truthy == true, let n = j?["nutrients"]?.object else { throw Supa.Failure(message: "That barcode isn’t known. Say what it is instead.") }
        return Product(id: code, name: j?["name"]?.string ?? "Food", n: n, serving: j?["serving"]?.double)
    }
    func amount(_ g: Double) -> [String: Double] { n.compactMapValues { $0.double.map { $0 * g / 100 } } }
}

/// How much of it: the ruler is grams.
private struct AmountSheet: View {
    let product: Product
    let done: () -> Void
    @Environment(TankModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var motor = RulerMotor(100, in: 5...1500, step: 5, bigStep: 50, snap: 5)
    var body: some View {
        let g = max(5, (motor.value / 5).rounded() * 5), a = product.amount(g)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(product.name).face(.title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Huge(text: Gym.num(g), unit: "g", value: g).animation(.snappy(duration: 0.16), value: g).padding(.top, 8)
                Text("\(Int((a["kcal"] ?? 0).rounded()).formatted()) kcal and \(Int((a["protein_g"] ?? 0).rounded())) g of protein.").face(.body).foregroundStyle(pal.dim).contentTransition(.numericText())
            }
            .padding(.horizontal, Look.side)
            GeometryReader { r in
                RulerFace(value: motor.value, perUnit: 2.6, step: 5, range: 5...1500, handX: r.size.width / 2, height: 96, base: 56, handHeight: 48,
                          mark: { u in Int(u) % 50 == 0 ? Mark(height: 28, opacity: 0.8) : Mark(height: 13, opacity: 0.36) }, label: { u in Int(u) % 50 == 0 ? "\(Int(u))" : nil })
                    .rulerDrag(motor, perUnit: 2.6)
            }
            .frame(height: 96).padding(.top, 12)
            Button("Add") {
                var n = a.mapValues { JSON.num(($0 * 10).rounded() / 10) }; n["kcal"] = nil; n["protein_g"] = nil
                app.eat("\(product.name), \(Gym.num(g)) g", kcal: a["kcal"] ?? 0, protein: a["protein_g"], extra: n, src: "barcode", on: app.eatDay ?? IL.today)
                done()
            }
            .buttonStyle(MainButton()).padding(.horizontal, Look.side).padding(.top, 10)
            Spacer(minLength: 0)
        }
        .padding(.top, 40)
        .presentationDetents([.height(440)])
        .onAppear { motor.place(product.serving ?? 100) }
    }
}

// MARK: - the camera

/// Asked once, before the first photo: it costs something, and it leaves the phone.
private struct PhotoQuestion: View {
    let app: TankModel
    let answer: (Bool) -> Void
    @Environment(\.pal) private var pal
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Let Claude look at it?").face(.title)
            Text("Your photo goes to Claude, who works out what’s on the plate. Each one uses about 2 cents of the money set aside for Claude. Barcodes are free.")
                .face(.body).foregroundStyle(pal.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            Button("Yes, use photos") { app.setPhotos(true); answer(true) }.buttonStyle(MainButton()).padding(.top, 24)
            Button("Only barcodes") { Buzz.tap(); answer(false) }.face(.body).foregroundStyle(pal.dim).frame(maxWidth: .infinity, minHeight: 52)
        }
        .foregroundStyle(pal.ink).padding(.horizontal, Look.side).padding(.top, 40)
    }
}

/// One camera for both: it takes a barcode by itself, and the button takes the plate.
private struct FoodCamera: View {
    static var works: Bool { DataScannerViewController.isSupported }
    let app: TankModel
    let photo: (UIImage) -> Void
    let code: (String) -> Void
    let close: () -> Void
    @State private var eye = Eye()
    @State private var busy = false
    @State private var ask = false
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Scanner(eye: eye, code: code).ignoresSafeArea()
            VStack {
                HStack {
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 48, height: 48) }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Close")
                }
                Spacer()
                Text(eye.denied ? "Tank may not use the camera. You can change that in the phone’s Settings." : "Your plate, or a barcode").face(.body, .medium).multilineTextAlignment(.center).foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 12).glassEffect(.regular, in: .capsule)
                Button { if app.photos { shoot() } else { ask = true } } label: { Circle().fill(.white).frame(width: 68, height: 68).padding(5).overlay(Circle().stroke(.white, lineWidth: 3)) }
                    .buttonStyle(Press()).padding(.top, 18).accessibilityLabel("Take the photo").opacity(eye.denied ? 0 : 1)
            }
            .padding(24)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $ask) { PhotoQuestion(app: app) { yes in ask = false; if yes { shoot() } }.sheetLook(.dark, app).presentationDetents([.height(330)]) }
    }
    private func shoot() {
        guard !busy else { return }
        busy = true; Buzz.firm()
        Task { if let i = try? await eye.scanner?.capturePhoto() { photo(i) }; busy = false }
    }
    @MainActor @Observable final class Eye { @ObservationIgnored var scanner: DataScannerViewController?; var denied = false }
    private struct Scanner: UIViewControllerRepresentable {
        let eye: Eye
        let code: (String) -> Void
        func makeCoordinator() -> Finder { Finder(code) }
        func makeUIViewController(context: Context) -> DataScannerViewController {
            let v = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])], qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: false)
            v.delegate = context.coordinator
            eye.scanner = v
            return v
        }
        func updateUIViewController(_ v: DataScannerViewController, context: Context) {
            Task { @MainActor in
                guard !v.isScanning else { return }
                do { try v.startScanning(); eye.denied = false } catch { eye.denied = !DataScannerViewController.isAvailable }
            }
        }
        static func dismantleUIViewController(_ v: DataScannerViewController, coordinator: Finder) { v.stopScanning() }
        final class Finder: NSObject, DataScannerViewControllerDelegate {
            let code: (String) -> Void
            private var found = false
            init(_ c: @escaping (String) -> Void) { code = c }
            func dataScanner(_ s: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
                guard !found, case .barcode(let b)? = items.first, let t = b.payloadStringValue, t.count >= 8 else { return }
                found = true; Buzz.done(); code(t)
            }
        }
    }
}

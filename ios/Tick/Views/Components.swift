import SwiftUI

/// The giant orange tick drawn over the screen when you finish something.
struct BigTick: View {
    @State private var trim: CGFloat = 0
    @State private var opacity: Double = 1
    var body: some View {
        TickShape()
            .trim(from: 0, to: trim)
            .stroke(Palette.accent, style: StrokeStyle(lineWidth: 24, lineCap: .round, lineJoin: .round))
            .frame(width: 240, height: 240)
            .opacity(opacity)
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.easeOut(duration: 0.42)) { trim = 1 }
                withAnimation(.easeIn(duration: 0.3).delay(0.6)) { opacity = 0 }
            }
            .accessibilityHidden(true)
    }
}

struct TickShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let s = min(r.width, r.height) / 100
        p.move(to: CGPoint(x: r.minX + 18 * s, y: r.minY + 52 * s))
        p.addLine(to: CGPoint(x: r.minX + 42 * s, y: r.minY + 74 * s))
        p.addLine(to: CGPoint(x: r.minX + 84 * s, y: r.minY + 24 * s))
        return p
    }
}

/// Square checkbox: orange with a tick when done.
struct Checkbox: View {
    let done: Bool
    @Environment(\.pal) private var pal
    var body: some View {
        ZStack {
            if done {
                RoundedRectangle(cornerRadius: 5).fill(Palette.accent)
                Image(systemName: "checkmark").font(.system(size: 12, weight: .black)).foregroundStyle(Color(hex: 0x111111))
                    .transition(.scale.combined(with: .opacity))
            } else {
                RoundedRectangle(cornerRadius: 5).strokeBorder(pal.ink, lineWidth: 2)
            }
        }
        .frame(width: 21, height: 21)
        .animation(.spring(response: 0.28, dampingFraction: 0.5), value: done)
    }
}

/// Text with an orange line through it that draws itself when done.
struct StrikeText: View {
    let text: String
    let done: Bool
    @Environment(\.pal) private var pal
    var body: some View {
        Text(text)
            .font(.geist(17))
            .foregroundStyle(done ? pal.faint : pal.ink)
            .fixedSize(horizontal: false, vertical: true)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Rectangle().fill(Palette.accent)
                        .frame(width: done ? g.size.width : 0, height: 2)
                        .position(x: (done ? g.size.width : 0) / 2, y: min(g.size.height / 2 + 1, 12))
                }
                .animation(.easeOut(duration: 0.3), value: done)
            }
    }
}

/// "Done →" — Syne with a thick orange underline.
struct BigLinkButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.pal) private var pal
    var body: some View {
        Button(action: action) {
            Text(title + " →")
                .font(.syne(24))
                .foregroundStyle(pal.ink)
                .padding(.bottom, 7)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.accent).frame(height: 4) }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(PushStyle())
    }
}

/// Small underlined text button ("Change bus").
struct SmallLink: View {
    let title: String
    let action: () -> Void
    @Environment(\.pal) private var pal
    var body: some View {
        Button(action: action) {
            Text(title).font(.geist(15, .semibold)).foregroundStyle(pal.sub).underline()
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PushStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(y: configuration.isPressed ? 3 : 0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

/// Section title with a thin line under it.
struct SectionHead: View {
    let title: String
    var trailing: String = ""
    @Environment(\.pal) private var pal
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.geist(16, .semibold)).foregroundStyle(pal.ink)
            Spacer()
            Text(trailing).font(.geist(14)).foregroundStyle(pal.faint)
        }
        .padding(.bottom, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(pal.line).frame(height: 1) }
    }
}

struct Hairline: View {
    @Environment(\.pal) private var pal
    var body: some View { Rectangle().fill(pal.line).frame(height: 1) }
}

/// "Done: Text Dan · Undo" at the bottom for a few seconds after anything you do.
struct UndoBar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        if let u = app.undo {
            HStack(spacing: 12) {
                Text(u.text).font(.geist(15)).foregroundStyle(pal.bg).lineLimit(2)
                Spacer(minLength: 8)
                Button { withAnimation(.easeOut(duration: 0.2)) { app.runUndo() } } label: {
                    Text("Undo").font(.geist(15, .semibold)).foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 16).padding(.trailing, 8)
            .background(pal.ink, in: RoundedRectangle(cornerRadius: 6))
            .padding(.horizontal, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(u.id)
        }
    }
}

/// The bottom bar: plain words, an orange dot under where you are.
struct TabBar: View {
    @Binding var tab: Int
    let names: [String]
    @Environment(\.pal) private var pal
    var body: some View {
        HStack(spacing: 0) {
            ForEach(names.indices, id: \.self) { i in
                Button {
                    if tab != i { UISelectionFeedbackGenerator().selectionChanged() }
                    tab = i
                } label: {
                    VStack(spacing: 5) {
                        Text(names[i]).font(.geist(14, tab == i ? .semibold : .medium))
                            .foregroundStyle(tab == i ? pal.ink : pal.faint)
                        Circle().fill(tab == i ? Palette.accent : .clear).frame(width: 5, height: 5)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 6)
        .background(pal.bg)
        .overlay(alignment: .top) { Hairline() }
    }
}

/// A small coloured circle with someone's first letter.
struct Avatar: View {
    let name: String
    var size: CGFloat = 36
    @Environment(\.pal) private var pal
    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.geist(size * 0.4, .semibold))
            .foregroundStyle(pal.ink)
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(pal.sub, lineWidth: 1.5))
    }
}

extension View {
    /// Sheets in the app's colours.
    func tickSheet(_ pal: Palette) -> some View {
        self.presentationBackground(pal.sheet)
            .presentationCornerRadius(26)
            .presentationDragIndicator(.visible)
    }
}

/// The big Syne sentence with tight lines (SwiftUI can't tighten line height itself).
struct BigSentence: UIViewRepresentable {
    let text: String
    var size: CGFloat = 46
    var color: UIColor
    func makeUIView(context: Context) -> UILabel {
        let l = UILabel()
        l.numberOfLines = 0
        l.lineBreakMode = .byWordWrapping
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        l.accessibilityTraits = .header
        return l
    }
    func updateUIView(_ l: UILabel, context: Context) {
        let font = UIFont(name: "Syne-ExtraBold", size: size) ?? .systemFont(ofSize: size, weight: .black)
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = size * 0.98
        p.maximumLineHeight = size * 0.98
        p.lineBreakMode = .byWordWrapping
        l.attributedText = NSAttributedString(string: text, attributes: [.font: font, .kern: -size * 0.04, .paragraphStyle: p, .foregroundColor: color, .baselineOffset: -size * 0.06])
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        let w = proposal.width ?? 340
        let s = uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: ceil(s.height))
    }
}

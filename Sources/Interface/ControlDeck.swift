import SwiftUI
import AppKit

struct ControlDeck: View {
    @State private var model = ControlDeckModel()
    let close: () -> Void
    let preview: (ExperienceSettings) -> Void

    private func local(_ en: String, _ pl: String) -> String {
        Locale.current.language.languageCode?.identifier == "pl" ? pl : en
    }

    private func tint(_ realm: Realm) -> Color {
        switch realm {
        case .neonStreets: return Color(red: 0.31, green: 0.65, blue: 0.73)
        case .neonSpire: return Color(red: 0.29, green: 0.72, blue: 0.73)
        case .ashfall: return .orange
        }
    }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("CYBERPUNK").font(.caption.monospaced()).tracking(3).foregroundStyle(.secondary)
                Text(local("City of the Future", "Miasto przyszłości")).font(.largeTitle.bold())
                Text(local("Choose a scene and adjust precipitation and lighting",
                           "Wybierz scenerię, dopasuj opady oraz oświetlenie")).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(local("Scene", "Scena")).font(.headline)
                HStack(spacing: 10) {
                    ForEach(Realm.allCases) { realm in
                        Button {
                            model.draft.realm = realm
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                RealmArtwork(realm: realm, tint: tint(realm))
                                    .frame(height: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .accessibilityHidden(true)
                                Image(systemName: realm.symbol).font(.title3).foregroundStyle(tint(realm))
                                Text(realm.title).font(.headline)
                                Text(realm.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                Spacer(minLength: 0)
                                if model.draft.realm == realm {
                                    Label(local("Selected", "Wybrano"), systemImage: "checkmark.circle.fill")
                                        .font(.caption2.weight(.semibold)).foregroundStyle(tint(realm))
                                } else {
                                    Text(" ").font(.caption2)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 148, alignment: .leading)
                            .padding(12)
                            .background(tint(realm).opacity(model.draft.realm == realm ? 0.15 : 0.04),
                                        in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(tint(realm).opacity(model.draft.realm == realm ? 0.8 : 0.15)))
                        }.buttonStyle(.plain)
                        .accessibilityAddTraits(model.draft.realm == realm ? .isSelected : [])
                    }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(local("Atmosphere", "Atmosfera")).font(.headline)
                    level(local("Precipitation", "Opady"), icon: "cloud.rain", value: $model.draft.rainfall)
                    level(local("Glass veil", "Zaparowanie"), icon: "humidity", value: $model.draft.veil)
                    level(local("Neon luminosity", "Jasność neonów"), icon: "sparkles", value: $model.draft.luminosity)
                    Divider()
                    Text(local("Experience", "Doświadczenie")).font(.headline)
                    Toggle(local("Chronograph", "Chronograf"), isOn: $model.draft.chronograph)
                    Toggle(local("Camera drift", "Dryf kamery"), isOn: $model.draft.cameraDrift)
                    Toggle(local("Independent displays", "Niezależne ekrany"), isOn: $model.draft.independentDisplays)
                    Picker(local("Rendering profile", "Profil renderowania"), selection: $model.draft.budget) {
                        ForEach(RenderBudget.allCases) { budget in
                            Text(budget == .adaptive ? local("Adaptive", "Adaptacyjny") :
                                 budget == .efficient ? local("Efficient", "Oszczędny") : local("Cinematic", "Filmowy"))
                                .tag(budget)
                        }
                    }.pickerStyle(.segmented)
                    Text(local("Adaptive follows power state. Efficient targets 30 FPS. Cinematic prefers 60 FPS.",
                               "Adaptacyjny uwzględnia zasilanie. Oszczędny celuje w 30 FPS, filmowy w 60 FPS."))
                        .font(.caption2).foregroundStyle(.secondary)
                }.padding(.trailing, 4)
            }.frame(maxHeight: 290)
            HStack {
                Button(local("Restore defaults", "Przywróć domyślne")) { model.reset() }
                Spacer()
                if let version = Bundle(for: ControlDeckWindow.self).object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text(version).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                doneButton
            }
        }
        .padding(22)
        .frame(width: 560, height: 625)
        .background(.regularMaterial)
        .onChange(of: model.draft) { _, value in
            ExperienceStore.save(value)
            preview(value)
        }
    }

    @ViewBuilder private var doneButton: some View {
        if #available(macOS 26.0, *) {
            Button(action: close) {
                Text(local("Done", "Gotowe")).fontWeight(.semibold).padding(.horizontal, 22).padding(.vertical, 8)
            }.buttonStyle(.plain).glassEffect(.regular, in: Capsule())
             .keyboardShortcut(.defaultAction)
        } else {
            Button(local("Done", "Gotowe"), action: close)
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
    }

    private func level(_ title: String, icon: String, value: Binding<Double>) -> some View {
        HStack {
            Label(title, systemImage: icon).frame(width: 175, alignment: .leading)
            Slider(value: value, in: 0...1, step: 0.05)
                .accessibilityLabel(title)
            Text(value.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
                .font(.caption.monospacedDigit()).frame(width: 44, alignment: .trailing)
        }
    }
}

/// Lightweight, original vector thumbnails rendered by SwiftUI Canvas.
private struct RealmArtwork: View {
    let realm: Realm
    let tint: Color
    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            context.fill(Path(bounds), with: .color(Color.black.opacity(0.9)))
            if realm == .neonStreets {
                let x = size.width, y = size.height
                let vanishing = CGPoint(x: x * 0.5, y: y * 0.82)
                var corridor = Path()
                corridor.move(to: CGPoint(x: 0, y: 0))
                corridor.addLine(to: CGPoint(x: x * 0.28, y: 0))
                corridor.addLine(to: vanishing)
                corridor.addLine(to: CGPoint(x: x * 0.11, y: y))
                corridor.addLine(to: CGPoint(x: 0, y: y))
                corridor.closeSubpath()
                let mirror = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: x, ty: 0)
                context.fill(corridor, with: .color(tint.opacity(0.35)))
                context.fill(corridor.applying(mirror), with: .color(tint.opacity(0.28)))
                let bridge = CGRect(x: x * 0.29, y: y * 0.58, width: x * 0.42, height: y * 0.09)
                context.fill(Path(bridge), with: .color(tint.opacity(0.48)))
                var road = Path()
                road.move(to: CGPoint(x: x * 0.11, y: y))
                road.addLine(to: vanishing)
                road.addLine(to: CGPoint(x: x * 0.89, y: y))
                context.stroke(road, with: .color(tint.opacity(0.56)), lineWidth: 0.8)
                return
            }
            let count = realm == .ashfall ? 9 : 15
            let width = size.width / CGFloat(count)
            for i in 0..<count {
                let fraction = CGFloat((i * 13 + 7) % 17) / 17
                let h = size.height * (0.25 + 0.62 * fraction) * (realm == .ashfall ? 0.66 : 1)
                let x = CGFloat(i) * width
                let rect = CGRect(x: x, y: size.height - h, width: width - 1, height: h)
                context.fill(Path(rect), with: .color(tint.opacity(0.12 + Double(fraction) * 0.32)))
                for j in 0..<Int(h / 5) where (i + j) % 3 == 0 {
                    let pane = CGRect(x: x + 2, y: size.height - h + CGFloat(j) * 5 + 2,
                                      width: max(1, width * 0.28), height: 2)
                    context.fill(Path(pane), with: .color((realm == .neonSpire && (i+j).isMultiple(of: 2) ? Color.orange : tint).opacity(0.8)))
                }
            }
        }
    }
}

final class ControlDeckWindow {
    let window: NSWindow
    private(set) var isDismissed = false

    init(preview: @escaping (ExperienceSettings) -> Void) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 625),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Cyberpunk"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: ControlDeck(close: { [weak self] in
            self?.dismiss()
        }, preview: preview))
    }

    func dismiss() {
        guard !isDismissed else { return }
        isDismissed = true
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else if let parent = NSApp.windows.first(where: { $0.attachedSheet === window }) {
            parent.endSheet(window)
        } else if window.isSheet || window.isVisible {
            NSApp.perform(NSSelectorFromString("endSheet:"), with: window)
        }
        window.orderOut(nil)
    }
}

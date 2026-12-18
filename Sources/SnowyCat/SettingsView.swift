import SwiftUI
import ServiceManagement

struct PlayActions {
    var buryDesktop: () -> Void
    var clearAllSnow: () -> Void
    var resetFireplace: () -> Void
    var callPets: () -> Void
    var bringPetsTogether: () -> Void
}

private enum Theme {
    static let bg = Color(red: 0.075, green: 0.086, blue: 0.15)
    static let sidebar = Color(red: 0.055, green: 0.063, blue: 0.12)
    static let card = Color(red: 0.11, green: 0.125, blue: 0.21)
    static let stroke = Color.white.opacity(0.07)
    static let accent = Color(red: 0.98, green: 0.45, blue: 0.25)
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case home = "Home", snow = "Snow", fireplace = "Fireplace", pets = "Pets", sounds = "Sounds", general = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .snow: return "snowflake"
        case .fireplace: return "flame.fill"
        case .pets: return "pawprint.fill"
        case .sounds: return "speaker.wave.2.fill"
        case .general: return "gearshape.fill"
        }
    }
    var comingSoon: Bool { [.sounds].contains(self) }
}

struct SettingsView: View {
    @ObservedObject var store: AppSettings
    let actions: PlayActions
    @State private var section: SettingsSection = .home

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.stroke).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    content
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 780, minHeight: 540)
        .background(Theme.bg)
        .preferredColorScheme(.dark)
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.1))
                    Image(systemName: "snowflake").font(.system(size: 15, weight: .semibold))
                }
                .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("SnowyCat").font(.system(size: 14, weight: .bold))
                    Text("Winter").font(.system(size: 11)).foregroundColor(.secondary)
                }
            }
            .padding(.bottom, 18)
            .padding(.top, 30)

            ForEach(SettingsSection.allCases) { s in
                Button { section = s } label: {
                    HStack(spacing: 10) {
                        Image(systemName: s.icon).frame(width: 18)
                        Text(s.rawValue)
                        Spacer()
                        if s.comingSoon {
                            Text("soon")
                                .font(.system(size: 9, weight: .semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Theme.accent.opacity(0.85)))
                        }
                    }
                    .font(.system(size: 13, weight: section == s ? .semibold : .regular))
                    .foregroundColor(section == s ? .white : .white.opacity(0.7))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(section == s ? Color.white.opacity(0.1) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Toggle(isOn: $store.config.paused.inverted) {
                Text(store.config.paused ? "Paused" : "Snowing")
                    .font(.system(size: 12, weight: .medium))
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
        }
        .padding(14)
        .frame(width: 200)
        .background(Theme.sidebar)
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch section {
        case .home: home
        case .snow: snow
        case .general: general
        case .fireplace: fireplace
        case .pets: pets
        case .sounds: comingSoon("Sounds", "Soft wind, crackling fire and sleigh bells, each with its own volume.")
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 18) {
            header("Home", "Make it snow on your Mac.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                FeatureCard(icon: "snowflake", tint: .blue, title: "Falling snow",
                            subtitle: "Gentle flakes drifting over your desktop.",
                            isOn: $store.config.fallingSnow)
                FeatureCard(icon: "macwindow", tint: .cyan, title: "Snow on windows",
                            subtitle: "Piles up on top of your windows. Shake one to knock it off.",
                            isOn: $store.config.snowOnWindows)
                FeatureCard(icon: "mountain.2.fill", tint: .indigo, title: "Snow on the ground",
                            subtitle: "A soft snowdrift along the bottom of each screen.",
                            isOn: $store.config.snowOnGround)
                FeatureCard(icon: "flame.fill", tint: .orange, title: "Fireplace",
                            subtitle: "A crackling pixel fire. Drag it anywhere on your desktop.",
                            isOn: $store.config.fireplace)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Play").font(.system(size: 15, weight: .bold))
                Text("A little fun, whenever you want it.").font(.system(size: 12)).foregroundColor(.secondary)
            }
            .padding(.top, 6)
            HStack(spacing: 10) {
                PlayButton(icon: "cloud.snow.fill", title: "Bury my desktop", action: actions.buryDesktop)
                PlayButton(icon: "wind", title: "Shake it all off", action: actions.clearAllSnow)
            }
            Text("Tip: grab any window and shake it left and right to knock the snow off.")
                .font(.system(size: 11)).foregroundColor(.secondary)
        }
    }

    private var snow: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Snow", "Tune how it looks and feels.")
            Group {
                SliderRow(title: "Snowfall", value: $store.config.intensity, range: 0...1, low: "Light", high: "Blizzard")
                SliderRow(title: "Flake size", value: $store.config.flakeSize, range: 0...1, low: "Tiny", high: "Big")
                SliderRow(title: "Wind", value: $store.config.wind, range: -1...1, low: "← Left", high: "Right →")
                SliderRow(title: "Snow depth on windows", value: $store.config.windowSnowDepth, range: 6...30, low: "Thin", high: "Thick")
                SliderRow(title: "How fast snow piles up", value: $store.config.accumulation, range: 0...1, low: "Slowly", high: "Quickly")
                SliderRow(title: "Snowdrift height", value: $store.config.groundDepth, range: 12...80, low: "Low", high: "High")
                ToggleRow(title: "Shake windows to knock snow off", isOn: $store.config.shakeToKnockOff)
            }
        }
    }

    private var fireplace: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Fireplace", "A cosy pixel fire on your desktop. Drag it anywhere; right-click it for quick options.")
            ToggleRow(title: "Show fireplace", isOn: $store.config.fireplace)
            HStack(spacing: 12) {
                ForEach(FireplaceStyle.allCases) { style in
                    FireplaceStyleCard(style: style, selected: store.config.fireplaceStyle == style) {
                        store.config.fireplaceStyle = style
                    }
                }
            }
            SliderRow(title: "Size", value: $store.config.fireplaceSize, range: 3...8, low: "Small", high: "Big")
            SliderRow(title: "Crackle volume", value: $store.config.fireplaceVolume, range: 0...1, low: "Off", high: "Loud")
            ToggleRow(title: "Keep in front of windows", subtitle: "Off: it sits on the desktop, behind your windows.",
                      isOn: $store.config.fireplaceOnTop)
            HStack {
                Button("Move it back to the corner") { actions.resetFireplace() }
                Spacer()
            }
        }
    }

    private var pets: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Pets", "Little friends who live along the bottom of your screen.")
            PetCard(species: Cat.lana, isOn: $store.config.blackCat,
                    blurb: "A slim black cat with warm brown eyes. Loves a good stretch and the odd burst of zoomies.")
            PetCard(species: Cat.tory, isOn: $store.config.brownCat,
                    blurb: "A big, round brown tabby. Never far from his ball of yarn.")
            PetCard(species: Corgi(), isOn: $store.config.corgi,
                    blurb: "A cheerful corgi with big ears and a fluffy bottom. Sploots, rolls over for belly rubs, play-bows and woofs.")
            PetCard(species: Bear(), isOn: $store.config.bear,
                    blurb: "A round little bear in a striped scarf. Snacks on honey, waves hello, catches snowflakes on his tongue and gives the best hugs.")
            VStack(alignment: .leading, spacing: 3) {
                Label("Stroke them with the cursor: they purr", systemImage: "heart.fill")
                Label("Click: a mew (or a woof) and a little hop", systemImage: "music.note")
                Label("Drag: pick them up, let go to drop them", systemImage: "hand.raised.fill")
            }
            .font(.system(size: 11)).foregroundColor(.white.opacity(0.75))
            .padding(.horizontal, 4)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Play together").font(.system(size: 13, weight: .medium))
                    Text("Every few minutes friends meet up: nose boops and snuggle naps, chases, Biscuit's greetings, Mishytka's bear hugs and shared honey, catching snowflakes together, a parade, or a pile-up nap.")
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.system(size: 11)).foregroundColor(.secondary)
                }
                Spacer()
                Button("Now!") { actions.bringPetsTogether() }
                    .controlSize(.small)
                    .disabled(!store.config.petsTogether || [store.config.blackCat, store.config.brownCat, store.config.corgi, store.config.bear].filter { $0 }.count < 2)
                Toggle("", isOn: $store.config.petsTogether).toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            SliderRow(title: "Size", value: $store.config.petSize, range: 2...4, low: "Small", high: "Big")
            SliderRow(title: "Sound volume", value: $store.config.petVolume, range: 0...1, low: "Off", high: "Loud")
            ToggleRow(title: "Naps by the fireplace", subtitle: "When the fireplace is on, they sometimes walk over and curl up next to it.",
                      isOn: $store.config.catSleepsByFire)
            HStack {
                Button("Call them over") { actions.callPets() }
                Spacer()
            }
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Settings", "General behaviour.")
            LaunchAtLoginRow()
            ToggleRow(title: "Pause all effects", subtitle: "Same as the switch in the sidebar and the menu bar.",
                      isOn: $store.config.paused)
            ToggleRow(title: "Hide in full-screen apps", subtitle: "Snow fades out when an app is full screen (videos, presentations).",
                      isOn: $store.config.pauseInFullScreen)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Smoothness").font(.system(size: 13, weight: .medium))
                    Text("Higher is smoother but uses more battery. Battery saver also draws snow at half resolution. Low Power Mode switches to it automatically.").font(.system(size: 11)).foregroundColor(.secondary)
                }
                Spacer()
                Picker("", selection: $store.config.frameRate) {
                    Text("Battery saver").tag(20)
                    Text("Balanced").tag(30)
                    Text("Smooth").tag(60)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 280)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            ScreenshotCard(config: $store.config)
            ToggleRow(title: "Hide from screen sharing", subtitle: "Asks apps not to capture the snow. Since macOS 15 many apps ignore this, so use the screenshot option above for screenshots.",
                      isOn: $store.config.hideFromScreenCapture)
            HStack {
                Button("Reset to defaults") { store.resetToDefaults() }
                Spacer()
                Text("SnowyCat \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")")
                    .font(.system(size: 11)).foregroundColor(.secondary)
            }
            .padding(.top, 8)
        }
    }

    private func comingSoon(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            header(title, "Coming soon.")
            Text(text).foregroundColor(.secondary)
        }
    }

    private func header(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 22, weight: .bold))
            Text(subtitle).font(.system(size: 12)).foregroundColor(.secondary)
        }
    }
}

// MARK: - Components

struct FeatureCard: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                ZStack {
                    Circle().fill(tint.opacity(isOn ? 0.9 : 0.35))
                    Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                }
                .frame(width: 28, height: 28)
                Spacer()
                Toggle("", isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            Spacer(minLength: 8)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(subtitle).font(.system(size: 11)).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(isOn ? tint.opacity(0.45) : Theme.stroke, lineWidth: 1))
    }
}

struct PlayButton: View {
    let icon: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundColor(Theme.accent)
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let low: String
    let high: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13, weight: .medium))
            HStack(spacing: 10) {
                Text(low).font(.system(size: 11)).foregroundColor(.secondary).frame(width: 56, alignment: .leading)
                Slider(value: $value, in: range)
                Text(high).font(.system(size: 11)).foregroundColor(.secondary).frame(width: 56, alignment: .trailing)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
    }
}

/// One pet: preview, name, on/off.
struct PetCard: View {
    let species: PetSpecies
    @Binding var isOn: Bool
    let blurb: String

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            PetPreview(species: species)
                .frame(width: 84 * species.sizeFactor, height: 103 * species.sizeFactor)
                .frame(width: 100, height: 122)
                .opacity(isOn ? 1 : 0.4)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(species.name).font(.system(size: 15, weight: .semibold))
                    Text(species.pronoun == "she" ? "♀" : "♂").foregroundColor(.secondary)
                    Spacer()
                    Toggle("", isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.small)
                }
                Text(blurb).font(.system(size: 12)).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
    }
}

/// The pet sitting and swishing its tail, for the settings page.
struct PetPreview: View {
    let species: PetSpecies
    @State private var frame = 0
    private let timer = Timer.publish(every: 1 / 3.5, on: .main, in: .common).autoconnect()

    var body: some View {
        let mods = PetMods(blink: frame % 14 == 13)
        Image(decorative: species.draw(.sit, frame: frame % 6, mods: mods).image(species.palette), scale: 1)
            .interpolation(.none)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .onReceive(timer) { _ in frame += 1 }
    }
}

/// A clickable preview of one fireplace style.
struct FireplaceStyleCard: View {
    let style: FireplaceStyle
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                let s = FireplaceArt.sprite(style)
                Image(decorative: s.frames[0], scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 96)
                Text(style.title).font(.system(size: 12, weight: selected ? .semibold : .regular))
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Theme.accent : Color.clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Start SnowyCat when you log in. The state lives in macOS (System Settings → General →
/// Login Items), so it's read from there rather than saved in our settings.
struct LaunchAtLoginRow: View {
    @State private var isOn = SMAppService.mainApp.status == .enabled
    @State private var error: String?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Open at login").font(.system(size: 13, weight: .medium))
                Text(error ?? "Start SnowyCat automatically when you log in.")
                    .font(.system(size: 11)).foregroundColor(error == nil ? .secondary : .orange)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { isOn }, set: { set($0) }))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .onAppear { isOn = SMAppService.mainApp.status == .enabled }
    }

    private func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = "Couldn't change it: \(error.localizedDescription)"
        }
        isOn = SMAppService.mainApp.status == .enabled
        if on, SMAppService.mainApp.status == .requiresApproval {
            self.error = "Approve SnowyCat in System Settings → General → Login Items."
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}

/// "Hide snow when taking a screenshot": toggle, permission status, shortcut lists.
struct ScreenshotCard: View {
    @Binding var config: SnowConfig
    @State private var allowed = ScreenshotGuard.hasPermission
    private let poll = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hide snow when taking a screenshot").font(.system(size: 13, weight: .medium))
                    Text("When you press a screenshot shortcut, the snow vanishes for a moment so it isn't in the picture. Works with Shottr, the macOS screenshot keys and most other tools.")
                        .font(.system(size: 11)).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: $config.hideForScreenshots).toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            if config.hideForScreenshots {
                if allowed {
                    Label("Accessibility access granted", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11)).foregroundColor(.green)
                } else {
                    HStack(spacing: 8) {
                        Label("Needs Accessibility access to see the shortcut", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11)).foregroundColor(.orange)
                        Spacer()
                        Button("Allow…") { ScreenshotGuard.requestPermission() }.controlSize(.small)
                    }
                }
                shortcutField("Full-screen shortcuts", text: $config.screenshotKeys,
                              hint: "Snow hides for about a second.")
                shortcutField("Area shortcuts", text: $config.screenshotAreaKeys,
                              hint: "Snow stays hidden until you finish dragging (or press Esc).")
                Text("Write shortcuts like shift+cmd+1 or ctrl+\\, separated by commas.")
                    .font(.system(size: 10)).foregroundColor(.secondary)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .onReceive(poll) { _ in allowed = ScreenshotGuard.hasPermission }
    }

    private func shortcutField(_ title: String, text: Binding<String>, hint: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12))
                Text(hint).font(.system(size: 10)).foregroundColor(.secondary)
            }
            .frame(width: 200, alignment: .leading)
            TextField("", text: text).textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced))
        }
    }
}

struct ToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let subtitle { Text(subtitle).font(.system(size: 11)).foregroundColor(.secondary) }
            }
            Spacer()
            Toggle("", isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
    }
}

extension Binding where Value == Bool {
    var inverted: Binding<Bool> {
        Binding(get: { !wrappedValue }, set: { wrappedValue = !$0 })
    }
}

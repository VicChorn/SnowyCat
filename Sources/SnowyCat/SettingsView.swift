import SwiftUI
import ServiceManagement

struct PlayActions {
    var buryDesktop: () -> Void
    var clearAllSnow: () -> Void
    var resetFireplace: () -> Void
    var resetTree: () -> Void = {}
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
    case home = "Home", snow = "Snow", fireplace = "Fireplace", tree = "Tree", lights = "Lights", pets = "Pets", sounds = "Sounds", general = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .snow: return "snowflake"
        case .fireplace: return "flame.fill"
        case .tree: return "tree.fill"
        case .lights: return "lightbulb.fill"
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
    /// `--page=Lights` opens Settings on that page (with `--settings`, for testing).
    @State private var section = SettingsSection.allCases.first { CommandLine.arguments.contains("--page=\($0.rawValue)") } ?? .home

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
        case .tree: treePage
        case .lights: lights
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
                FeatureCard(icon: "tree.fill", tint: .green, title: "Christmas tree",
                            subtitle: "Twinkling lights, and snow that settles on its branches.",
                            isOn: $store.config.christmasTree)
                FeatureCard(icon: "lightbulb.fill", tint: .yellow, title: "Lights on windows",
                            subtitle: "A blinking garland along the top of your windows.",
                            isOn: $store.config.windowLights)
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
                choices("How flakes look", FlakeLook.allCases, \.title, $store.config.flakeLook)
                if store.config.flakeLook != .round {
                    SliderRow(title: "How well flakes show on white",
                              value: $store.config.flakeStrength, range: 0.1...1, low: "Faint", high: "Clear")
                }
                SliderRow(title: "Wind", value: $store.config.wind, range: -1...1, low: "← Left", high: "Right →")
                SliderRow(title: "Snow height on windows", value: $store.config.windowSnowDepth, range: 2...30, low: "Thin", high: "Thick")
                SliderRow(title: "How fast snow piles up", value: $store.config.accumulation, range: 0...1, low: "Slowly", high: "Quickly")
                SliderRow(title: "Snow height along the bottom", value: $store.config.groundDepth, range: 4...80, low: "Low", high: "High")
                choices("Colour of settled snow", SnowTint.allCases, \.title, $store.config.snowTint)
                choices("Edge of settled snow", SnowEdge.allCases, \.title, $store.config.snowEdge)
                ToggleRow(title: "Shake windows to knock snow off", isOn: $store.config.shakeToKnockOff)
                choices("How it falls", ShakeStyle.allCases, \.title, $store.config.shakeStyle)
            }
        }
    }

    private var treePage: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Christmas tree", "A twinkling pixel tree. Snow settles on its branches while it snows: drag it quickly left and right to shake it off. Right-click it for quick options.")
            ToggleRow(title: "Show Christmas tree", isOn: $store.config.christmasTree)
            HStack(spacing: 12) {
                ForEach(TreeStyle.allCases) { style in
                    TreeStyleCard(style: style, selected: store.config.treeStyle == style) {
                        store.config.treeStyle = style
                    }
                }
            }
            SliderRow(title: "Size", value: $store.config.treeSize, range: 3...7, low: "Small", high: "Big")
            ToggleRow(title: "Keep in front of windows", subtitle: "Off: it stands on the desktop, behind your windows.",
                      isOn: $store.config.treeOnTop)
            HStack {
                Button("Move it back to the corner") { actions.resetTree() }
                Spacer()
            }
        }
    }

    private var lights: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Christmas lights", "Garlands on your windows. They swing when you drag a window, and clicks go straight through them.")
            ToggleRow(title: "Lights on windows", isOn: $store.config.windowLights)
            ToggleRow(title: "One string for the whole screen", subtitle: "In the snow along the bottom. Works with or without lights on windows.",
                      isOn: $store.config.lightsString)
            LightsPreview(config: store.config)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(LightStyle.allCases) { s in
                    ChoiceCard(title: s.title, selected: store.config.lightsStyle == s) { store.config.lightsStyle = s } picture: {
                        GarlandImage(spec: LightSpec(style: s, place: .hang, x: 84, y: 12, count: s == .fairy ? 6 : 4, size: 2,
                                                     glow: store.config.lightsGlow, outline: store.config.lightsOutline),
                                     blink: .steady, width: 92, height: 50)
                            .frame(height: 56)
                    }
                }
            }
            places("In the snow on top: covers nothing inside the window", LightPlace.allCases.filter(\.inSnow))
            places("Hanging along the edge", LightPlace.allCases.filter { !$0.inSnow })
            ToggleRow(title: "Only on the window you're using", subtitle: "When you switch windows, the lights fade out on one and in on the other.",
                      isOn: $store.config.lightsActiveOnly)
            ToggleRow(title: "Fade when the pointer is near", subtitle: "So tabs and titles stay easy to read and click.", isOn: $store.config.lightsFade)
            ToggleRow(title: "Glow", isOn: $store.config.lightsGlow)
            ToggleRow(title: "Dark outline", isOn: $store.config.lightsOutline)
            choices("Blinking", LightBlink.allCases, \.title, $store.config.lightsBlink)
            let place = store.config.lightsPlace, limits = place.limits
            if !place.inSnow {
            SliderRow(title: "Width of each swag (X)", value: $store.config.lightsX, range: limits.x, low: "Narrow", high: "Wide")
            SliderRow(title: place == .above ? "How high they rise (Y)" : "How low they hang (Y)",
                      value: $store.config.lightsY, range: 0...min(limits.y.upperBound, LightPlace.deepest(store.config.lightsX)), low: "Straight", high: "Deep")
            SliderRow(title: "Lights on each swag", value: $store.config.lightsCount, range: 1...max(2, min(limits.count.upperBound, LightPlace.most(store.config.lightsX, store.config.lightsSize))), low: "Few", high: "Many")
            } else if place != .corner {
                SliderRow(title: "Space between lights", value: $store.config.lightsX, range: limits.x, low: "Close", high: "Far")
            }
            SliderRow(title: "Light size", value: $store.config.lightsSize, range: limits.size, low: "Tiny", high: "Big")
            HStack {
                Button("Back to the original look") {
                    let d = SnowConfig()
                    var c = store.config
                    (c.lightsStyle, c.lightsPlace, c.lightsBlink) = (d.lightsStyle, d.lightsPlace, d.lightsBlink)
                    (c.lightsX, c.lightsY, c.lightsCount, c.lightsSize) = (d.lightsX, d.lightsY, d.lightsCount, d.lightsSize)
                    (c.lightsGlow, c.lightsOutline, c.lightsFade, c.lightsActiveOnly) = (d.lightsGlow, d.lightsOutline, d.lightsFade, d.lightsActiveOnly)
                    store.config = c
                }
                Spacer()
            }
        }
    }

    private func places(_ title: String, _ all: [LightPlace]) -> some View {
        choices(title, all, \.title, Binding(get: { store.config.lightsPlace }, set: { p in
            var c = store.config            // each place starts from numbers that suit it
            c.lightsPlace = p
            (c.lightsX, c.lightsY, c.lightsCount, c.lightsSize) = p.suits
            store.config = c
        }))
    }

    private func choices<T: Hashable>(_ title: String, _ all: [T], _ name: KeyPath<T, String>, _ value: Binding<T>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13, weight: .medium))
            HStack(spacing: 8) {
                ForEach(all, id: \.self) { v in
                    ChoiceCard(title: v[keyPath: name], selected: value.wrappedValue == v) { value.wrappedValue = v } picture: { EmptyView() }
                }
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
            ToggleRow(title: "Naps by the fireplace", subtitle: "When the fireplace or the tree is out, they sometimes walk over and curl up next to it.",
                      isOn: $store.config.catSleepsByFire)
            ToggleRow(title: "Play with the pointer", subtitle: "Bring the pointer down near them and now and then one chases it and pounces. Keep it still and they curl up beside it.",
                      isOn: $store.config.petsChasePointer)
            NudgeRow(isOn: $store.config.petsNudgeWindows)
            ToggleRow(title: "Climb onto windows (demo)", subtitle: "They jump up onto low windows (within about three times their height) and walk along the top, riding along if you move the window. You can also drop a pet onto a window.",
                      isOn: $store.config.petsClimbWindows)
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
                    Text("Higher is smoother but uses more battery. Battery saver also draws snow at half resolution on Retina displays. In Low Power Mode, Smooth becomes Balanced.").font(.system(size: 11)).foregroundColor(.secondary)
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

/// The "nudge windows" switch, with the Accessibility permission it needs.
struct NudgeRow: View {
    @Binding var isOn: Bool
    @State private var allowed = WindowMover.allowed
    private let poll = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Gently push windows").font(.system(size: 13, weight: .medium))
                    Text("Now and then a pet leans on a window near the bottom of the screen and pushes it 10–20 points. Only while you're not using the mouse or keyboard.")
                        .font(.system(size: 11)).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            if isOn && !allowed {
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill").foregroundColor(.orange)
                    Text("Needs Accessibility access (the same as snow-free screenshots).").font(.system(size: 11))
                    Spacer()
                    Button("Allow…") { ScreenshotGuard.requestPermission() }.controlSize(.small)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .onReceive(poll) { _ in allowed = WindowMover.allowed }
        .onChange(of: isOn) { on in
            if on && !WindowMover.allowed { ScreenshotGuard.requestPermission() }   // ask only once it's wanted
        }
    }
}

/// A clickable, twinkling preview of one tree style.
struct TreeStyleCard: View {
    let style: TreeStyle
    let selected: Bool
    let action: () -> Void
    @State private var frame = 0
    private let timer = Timer.publish(every: 0.3, on: .main, in: .common).autoconnect()

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(decorative: TreeArt.grid(style: style, frame: frame % TreeArt.lightFrames, stage: 8).image(TreeArt.palette(style)), scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 110)
                Text(style.title).font(.system(size: 12, weight: selected ? .semibold : .regular))
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Theme.accent : Color.clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onReceive(timer) { _ in frame += 1 }
    }
}

/// A clickable choice, with an optional picture.
struct ChoiceCard<Picture: View>: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                picture()
                Text(title).font(.system(size: 12, weight: selected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.vertical, 10).padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Theme.accent : Color.clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The lights on a pretend window, just as they will look.
struct LightsPreview: View {
    let config: SnowConfig
    @State private var time = 0.0
    private let timer = Timer.publish(every: 0.125, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.2, green: 0.36, blue: 0.38))
            GeometryReader { geo in
                let w = max(240, geo.size.width - 60)
                VStack(spacing: 0) {
                    Color(white: 0.88).frame(height: 24)
                    Color(white: 0.13)
                }
                .frame(width: w, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(alignment: .topLeading) {
                    let snowy = config.lightsPlace.inSnow && config.snowOnWindows
                    if snowy {
                        Path { p in
                            p.move(to: CGPoint(x: 3, y: 1))
                            for x in stride(from: 2, through: w - 2, by: 3) { p.addLine(to: CGPoint(x: x, y: -Self.snow(x, w, config))) }
                            p.addLine(to: CGPoint(x: w - 3, y: 1))
                        }
                        .fill(Color(cgColor: config.snowTint.fill.cgColor()))
                    }
                    GarlandImage(spec: config.lightSpec(unit: 1), blink: config.lightsBlink, width: w, height: 150, time: time,
                                 snow: { snowy ? Self.snow($0, w, config) : 0 })
                }
                .offset(x: 30, y: 74)
            }
        }
        .frame(height: 210)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .opacity(config.windowLights ? 1 : 0.45)
        .onReceive(timer) { _ in if config.lightsBlink != .steady { time += 0.125 } }
    }

    private static func snow(_ x: Double, _ w: Double, _ c: SnowConfig) -> Double {
        c.windowSnowDepth * (0.76 + 0.15 * sin(x / 41 + 1) + 0.06 * sin(x / 17 + 2)) * pow(sin(max(0, min(1, (min(x, w - x) - 3) / 20)) * .pi / 2), 0.8)
    }
}

/// A garland for a window of the given size, measured from that window's top-left corner.
struct GarlandImage: View {
    @Environment(\.displayScale) private var scale
    let spec: LightSpec         // in points
    let blink: LightBlink
    let width: Double, height: Double
    var time = 0.0
    var snow: (Double) -> Double = { _ in 0 }

    var body: some View {
        let u = Double(scale)
        let art = LightsArt(LightSpec(style: spec.style, place: spec.place, x: spec.x * u, y: spec.y * u, count: spec.count, size: spec.size * u,
                                       glow: spec.glow, outline: spec.outline, snow: spec.snow), unit: u)
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(art.strips(width: width * u, height: height * u).enumerated()), id: \.offset) { _, s in
                if let i = art.image(s, blink: blink, time: time, snow: { snow($0 / u) * u }) {
                    Image(decorative: i, scale: u).offset(x: Double(s.ox) / u, y: Double(s.oy) / u)
                }
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .allowsHitTesting(false)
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

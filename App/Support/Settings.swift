import ColoringCore
import SwiftUI

enum SettingKey {
    static let sounds = "sounds"
    /// Whatever the system asks for: the end is dull without them.
    static let animations = "animations"
    static let showTimer = "showTimer"
    static let table = "table"
    static let mode = "mode"
    static let daily = "daily"
    static let recent = "recentPictures"
    static let hidesFinished = "hidesFinished"
}

/// What surrounds the page. The names are those in backups.
enum TableStyle: String, CaseIterable, Identifiable {
    case mist, linen, sage, slate, navy, oak
    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .mist: "Mist"
        case .linen: "Linen"
        case .sage: "Sage"
        case .slate: "Slate"
        case .navy: "Navy"
        case .oak: "Oak"
        }
    }

    private var colour: Colour {
        switch self {
        case .mist: Colour(red: 0xDF, green: 0xE3, blue: 0xEA)
        case .linen: Colour(red: 0xE6, green: 0xDC, blue: 0xCB)
        case .sage: Colour(red: 0xC5, green: 0xD2, blue: 0xC0)
        case .slate: Colour(red: 0x40, green: 0x45, blue: 0x4D)
        case .navy: Colour(red: 0x1C, green: 0x2B, blue: 0x4F)
        case .oak: Colour(red: 0x87, green: 0x61, blue: 0x3D)
        }
    }
    var isLight: Bool { colour.isLight }
    var color: Color { Color(cgColor: colour.cgColor) }
}

/// The settings that are part of a backup.
extension Backup.Settings {
    static func current(_ defaults: UserDefaults = .standard) -> Self {
        var settings = Self()
        settings.sounds = defaults.object(forKey: SettingKey.sounds) as? Bool ?? settings.sounds
        settings.animations = defaults.object(forKey: SettingKey.animations) as? Bool ?? settings.animations
        settings.showTimer = defaults.object(forKey: SettingKey.showTimer) as? Bool ?? settings.showTimer
        settings.table = defaults.string(forKey: SettingKey.table) ?? settings.table
        settings.mode = defaults.string(forKey: SettingKey.mode).flatMap(Game.Mode.init) ?? settings.mode
        return settings
    }

    func apply(to defaults: UserDefaults = .standard) {
        defaults.set(sounds, forKey: SettingKey.sounds)
        defaults.set(animations, forKey: SettingKey.animations)
        defaults.set(showTimer, forKey: SettingKey.showTimer)
        if TableStyle(rawValue: table) != nil { defaults.set(table, forKey: SettingKey.table) }
        defaults.set(mode.rawValue, forKey: SettingKey.mode)
    }
}

/// Small circles to choose the background from.
struct TableChoice: View {
    @AppStorage(SettingKey.table) private var table = TableStyle.mist

    var body: some View {
        HStack(spacing: 8) {
            ForEach(TableStyle.allCases) { style in
                Button { table = style } label: {
                    Circle().fill(style.color).strokeBorder(.secondary.opacity(0.6))
                        .frame(width: 34, height: 34).padding(5)
                        .overlay { if table == style { Circle().strokeBorder(.tint, lineWidth: 3) } }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(style.title))
                .accessibilityAddTraits(table == style ? .isSelected : [])
                .accessibilityIdentifier("table-\(style.rawValue)")
            }
        }
    }
}

/// Easy, medium or hard, announced by the app.
enum Level {
    static func name(_ level: Int) -> LocalizedStringResource {
        switch level {
        case 0: "Line drawing"
        case 1: "Easy"
        case 2: "Medium"
        default: "Hard"
        }
    }
}

enum TimeText {
    /// 4:05 or 1:02:03.
    static func clock(_ seconds: Double) -> String {
        let whole = Duration.seconds(Int(seconds))
        return seconds >= 3600
            ? whole.formatted(.time(pattern: .hourMinuteSecond))
            : whole.formatted(.time(pattern: .minuteSecond))
    }
}

extension Double {
    /// 99 % until really everything is done.
    var percent: String { ((self * 100).rounded(.down) / 100).formatted(.percent.precision(.fractionLength(0))) }
}

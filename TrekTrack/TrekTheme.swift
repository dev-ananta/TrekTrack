//
//  TrekTheme.swift
//  TrekTrack
//
//  Created by Anant Parikh on 12/18/26.
//

import SwiftUI

// MARK: - Design tokens

/// One place for every color, spacing and shape in TrekTrack.
enum TrekTheme {
    enum Spacing {
        /// Between sections on a screen.
        static let section: CGFloat = 24
        /// Between a section header and its content.
        static let block: CGFloat = 14
        /// Between rows inside a card.
        static let row: CGFloat = 12
        /// Inside a card.
        static let card: CGFloat = 18
        /// Screen edge margin.
        static let screen: CGFloat = 20
    }

    enum Radius {
        static let card: CGFloat = 20
        static let tile: CGFloat = 14
    }

    static let maxContentWidth: CGFloat = 760

    // Semantic colors
    static let accent = Color(red: 0.13, green: 0.47, blue: 0.55)
    static let destination = Color.red
    static let liveTrack = Color.orange
    static let favorite = Color.yellow
    static let warning = Color.orange
    static let tileBackground = Color.secondary.opacity(0.12)

    static func pageBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.07, green: 0.08, blue: 0.09)
            : Color(red: 0.96, green: 0.97, blue: 0.98)
    }

    static func cardBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.13, green: 0.14, blue: 0.16)
            : Color.white
    }
}

// MARK: - Modifiers

private struct TrekCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(TrekTheme.Spacing.card)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                TrekTheme.cardBackground(colorScheme),
                in: RoundedRectangle(cornerRadius: TrekTheme.Radius.card, style: .continuous)
            )
    }
}

private struct TrekScreenBackgroundModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.background(TrekTheme.pageBackground(colorScheme).ignoresSafeArea())
    }
}

extension View {
    /// The standard TrekTrack card.
    func trekCard() -> some View {
        modifier(TrekCardModifier())
    }

    /// The standard TrekTrack page background.
    func trekScreenBackground() -> some View {
        modifier(TrekScreenBackgroundModifier())
    }

    /// Main action on a screen or card.
    func trekPrimaryButton(tint: Color = TrekTheme.accent) -> some View {
        buttonStyle(.borderedProminent).tint(tint)
    }

    /// Secondary or destructive action.
    func trekSecondaryButton(tint: Color? = nil) -> some View {
        buttonStyle(.bordered).tint(tint)
    }
}

// MARK: - Building blocks

/// A scrolling screen with TrekTrack's background, margins and section spacing.
struct TrekScreen<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TrekTheme.Spacing.section) {
                content
            }
            .padding(TrekTheme.Spacing.screen)
            .frame(maxWidth: TrekTheme.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
        .trekScreenBackground()
    }
}

/// Title + optional subtitle used above every section.
struct TrekSectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.trekDisplay(20))
                .accessibilityAddTraits(.isHeader)

            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// A section header followed by its content.
struct TrekSection<Content: View>: View {
    let title: String
    var subtitle: String?
    private let content: Content

    init(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TrekTheme.Spacing.block) {
            TrekSectionHeader(title: title, subtitle: subtitle)
            content
        }
    }
}

/// The round walking / cycling icon used in route rows and journey rows.
struct ModeBadge: View {
    let mode: TravelMode
    var isDimmed = false

    var body: some View {
        Image(systemName: mode.systemImage)
            .font(.headline)
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(mode.color.opacity(isDimmed ? 0.35 : 1), in: Circle())
            .accessibilityHidden(true)
    }
}


// MARK: - Custom font

extension Font {
    /// TrekTrack's heading font (Outfit SemiBold). It still scales with the user's text-size setting.
    static func trekDisplay(_ size: CGFloat, relativeTo style: Font.TextStyle = .title3) -> Font {
        .custom("Outfit-SemiBold", size: size, relativeTo: style)
    }
}

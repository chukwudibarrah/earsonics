// earsonics-iOS/Theme/PlatformModifiers.swift
import SwiftUI

// The pages here are also the Mac app's. These are the few modifiers the
// Mac doesn't have, or that say something different there.

extension View {
    /// A detail page's small title. (The Mac's titles are always in the
    /// window's toolbar.)
    func inlinePageTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// A field for something typed exactly, like an address or a user name.
    func exactTextEntry(isURL: Bool = false) -> some View {
        #if os(iOS)
        keyboardType(isURL ? .URL : .default).textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        autocorrectionDisabled()
        #endif
    }
}

extension View {
    /// A menu that shows only its icon. (On the Mac a menu is otherwise a
    /// bordered button with an arrow.)
    func iconMenu() -> some View {
        #if os(macOS)
        menuStyle(.button).buttonStyle(SymbolButtonStyle(size: 32)).menuIndicator(.hidden).fixedSize()
        #else
        self
        #endif
    }

    /// Gives a cover the room before the space around it. (On an iPad the
    /// two share it.)
    func coverTakesRoomFirst() -> some View {
        #if os(macOS)
        layoutPriority(1)
        #else
        self
        #endif
    }
}

extension View {
    /// Buttons that show only a symbol. On the Mac a plain button takes
    /// clicks on the symbol itself and nowhere else (not on a circle drawn
    /// around it, say), so this gives it room: at least `size` points each way.
    func symbolButton(size: CGFloat = 32) -> some View {
        #if os(macOS)
        buttonStyle(SymbolButtonStyle(size: size))
        #else
        buttonStyle(.plain)
        #endif
    }

    /// Keeps clicks between a floating card's controls from reaching the
    /// page behind it.
    func blocksClicksBehind() -> some View {
        #if os(macOS)
        background { Color.clear.contentShape(Rectangle()).onTapGesture {}.accessibilityHidden(true) }
        #else
        self
        #endif
    }
}

#if os(macOS)
private struct SymbolButtonStyle: ButtonStyle {
    let size: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            // Its real size: an area reaching past it gets no clicks.
            .frame(minWidth: size, minHeight: size)
            .contentShape(Rectangle())
    }
}
#endif

/// A list row that does something when pressed and can also be dragged to
/// reorder. (On the Mac a button would keep the mouse to itself, and the row
/// couldn't be picked up.)
struct PressableRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        #if os(macOS)
        label()
            .onTapGesture(perform: action)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
        #else
        Button(action: action, label: label).buttonStyle(.plain)
        #endif
    }
}

/// Wording for how things are done on this device.
enum Wording {
    #if os(macOS)
    static let tap = "Click"
    static let hold = "Control-click"
    #else
    static let tap = "Tap"
    static let hold = "touch and hold"
    #endif
}

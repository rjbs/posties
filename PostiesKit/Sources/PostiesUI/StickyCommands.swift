import PostiesKit
import SwiftUI

/// The Sticky menu: what a sticky's title bar menu does, for the sticky in
/// front, with shortcuts.  Float on Top and Translucent have the
/// shortcuts Stickies gives them.
struct StickyCommands: Commands {
  let model: AppModel

  var body: some Commands {
    let sticky = model.frontSticky
    let ref = sticky?.ref
    let note = ref.flatMap(model.note(for:))
    let canEdit = note.map { !$0.isReadOnly } ?? false

    CommandMenu("Sticky") {
      Menu("Color") {
        ForEach(Array(StickyColor.allCases.enumerated()), id: \.element) { index, color in
          Toggle(
            "\(color.emoji.map(String.init) ?? "◻️") \(color.rawValue.capitalized)",
            isOn: Binding(
              get: { note.map { StickyColor.parse(title: $0.title).color } == color },
              set: { _ in if let ref { model.setColor(color, of: ref) } }
            )
          )
          // Grey, the color of no emoji, is 0; the rest are 1 to 9.
          .keyboardShortcut(KeyEquivalent(Character(String(index))), modifiers: .command)
          .disabled(!canEdit)
        }
      }
      .disabled(!canEdit)

      Divider()
      Toggle("Float on Top", isOn: Binding(
        get: { sticky?.layout.isFloating ?? false },
        set: { _ in sticky?.toggleFloating() }
      ))
      .keyboardShortcut("f", modifiers: [.command, .option])
      .disabled(sticky == nil)
      Toggle("Translucent", isOn: Binding(
        get: { sticky?.layout.isTranslucent ?? false },
        set: { _ in sticky?.toggleTranslucent() }
      ))
      .keyboardShortcut("t", modifiers: [.command, .option])
      .disabled(sticky == nil)
      Toggle("Monospaced", isOn: Binding(
        get: { sticky?.layout.isMonospaced ?? false },
        set: { _ in sticky?.toggleMonospaced() }
      ))
      .disabled(sticky == nil)
      Button(sticky?.layout.isCollapsed == true ? "Expand" : "Collapse") {
        sticky?.toggleCollapsed()
      }
      .disabled(sticky == nil)

      Divider()
      Button("Rename…") { sticky?.renameRequested = true }
        .disabled(!canEdit)
      Menu("Move to Account") {
        ForEach(model.accounts.filter { $0.name != ref?.account }) { account in
          Button(account.name) { if let ref { model.move(ref, to: account.name) } }
            .disabled(!canEdit)
        }
      }
      .disabled(!canEdit || model.accounts.count < 2)
    }
  }
}

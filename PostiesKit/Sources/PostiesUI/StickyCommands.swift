import PostiesKit
import SwiftUI

/// The Color and Sticky menus: what a sticky's title bar menu does, for
/// the sticky in front, with shortcuts.  Color is a menu of its own, and
/// Float on Top and Translucent have their shortcuts, as in Stickies.
struct StickyCommands: Commands {
  let model: AppModel

  var body: some Commands {
    let sticky = model.frontSticky
    let ref = sticky?.ref
    let note = ref.flatMap(model.note(for:))
    let canEdit = note.map { !$0.isReadOnly } ?? false

    CommandMenu("Color") {
      ColorMenuItems(
        current: note.map { StickyColor.parse(title: $0.title).color },
        withShortcuts: true
      ) { color in
        if let ref { model.setColor(color, of: ref) }
      }
      .disabled(!canEdit)
    }

    CommandMenu("Sticky") {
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

import AppKit
import SwiftUI

/// The app delegate, which owns the model, so that it can reopen stickies
/// at launch and tell the model when the app is quitting.
@MainActor
public final class PostiesAppDelegate: NSObject, NSApplicationDelegate {
  public let model = AppModel()

  override public init() {}

  public func applicationDidFinishLaunching(_ notification: Notification) {
    Task {
      await model.load()
      await model.restoreStickies()
    }
  }

  /// Saves unsaved edits before quitting.  They are saved to the mirror,
  /// and reach the server at the next sync, even if that is the next launch.
  public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    model.isTerminating = true
    Task {
      await model.flushEdits()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}

/// Every scene Posties has: the notes list and the account settings.
/// Stickies are not a scene; see StickyWindowController.
public struct PostiesScenes: Scene {
  let model: AppModel

  public init(model: AppModel) {
    self.model = model
  }

  public var body: some Scene {
    Window("Notes", id: "notes") {
      NotesView()
        .environment(model)
    }
    // Shown at launch only if it was open when Posties last quit.  When
    // closed, Window > Notes opens it.
    .defaultLaunchBehavior(NotesWindow.isOpen ? .presented : .suppressed)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("New Sticky") { model.newSticky() }
          .keyboardShortcut("n")
      }
      FormatCommands()
      StickyCommands(model: model)
      CommandGroup(before: .windowArrangement) {
        NotesWindowButton()
      }
    }

    Settings {
      TabView {
        Tab("Accounts", systemImage: "person.crop.circle") {
          AccountsSettings()
        }
        Tab("Appearance", systemImage: "textformat") {
          AppearanceSettings()
        }
      }
      .environment(model)
    }
  }
}

/// Whether the Notes window is open, remembered from one run to the next.
/// It is open the first time Posties runs.
enum NotesWindow {
  @MainActor static var isOpen: Bool {
    get { UserDefaults.standard.object(forKey: "notesWindowOpen") as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: "notesWindowOpen") }
  }
}

/// Window > Notes, which opens the Notes window or brings it forward.
/// SwiftUI does not list it in the Window menu itself.
private struct NotesWindowButton: View {
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    Button("Notes") { openWindow(id: "notes") }
      .keyboardShortcut("l")
    Divider()
  }
}

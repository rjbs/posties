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
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("New Sticky") { model.newSticky() }
          .keyboardShortcut("n")
      }
      FormatCommands()
      StickyCommands(model: model)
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

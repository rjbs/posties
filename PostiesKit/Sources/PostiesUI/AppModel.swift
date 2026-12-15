import AppKit
import Foundation
import JinxStore
import Observation
import PostiesKit

/// Names one sticky: a note, by its account and local key.  It is the
/// value each sticky window is opened for.
public struct StickyRef: Codable, Hashable, Sendable {
  public var account: String
  public var key: LocalKey

  public init(account: String, key: LocalKey) {
    self.account = account
    self.key = key
  }
}

public enum AppModelError: Error, LocalizedError {
  case noToken(String)
  case badName
  case duplicateName(String)
  case noAccounts
  case moveNotSaved(String, String)

  public var errorDescription: String? {
    switch self {
    case .noToken(let name): "There is no token in the Keychain for \(name)."
    case .badName: "An account name must be non-empty and contain no slash."
    case .duplicateName(let name): "There is already an account named \(name)."
    case .noAccounts: "Add an account in Settings to make stickies."
    case .moveNotSaved(let name, let reason):
      "The note could not be saved to \(name), so it was left where it was.  \(reason)"
    }
  }
}

/// Every account Posties is set up for, each syncing in the background.
@MainActor @Observable
public final class AppModel {
  /// Every account set up, by name, in the order the user has put them.
  /// It includes accounts that failed to open or are still opening.
  public private(set) var accountNames: [String] = []
  /// The accounts that are open, in the order of `accountNames`.
  public private(set) var accounts: [AccountModel] = []
  /// Accounts that could not be opened at launch, by name, with why.
  public private(set) var loadFailures: [String: String] = [:]
  /// Set as the app quits, so that sticky windows closing then are not
  /// taken as the user closing them.
  @ObservationIgnored public var isTerminating = false
  @ObservationIgnored private var stickyWindows: [StickyRef: StickyWindowController] = [:]
  /// The sticky whose window is key, for the Sticky menu to act on.
  var frontSticky: StickyWindowController?
  /// New stickies not yet named, which have no note and so no ref.
  @ObservationIgnored private var drafts: [StickyWindowController] = []
  /// Drafts whose notes are being made.
  @ObservationIgnored private var committing: Set<ObjectIdentifier> = []
  /// Stickies being opened, whose layout is still being read.
  @ObservationIgnored private var opening: Set<StickyRef> = []
  @ObservationIgnored private let registry = AccountRegistry()
  @ObservationIgnored private var loading: Task<Void, Never>?

  // MARK: - Appearance
  //
  // The size of every sticky's text.  It is this Mac's preference, kept
  // in user defaults; nothing about it syncs.  The typeface is the system
  // font, or its monospaced face for a sticky switched to that.

  public var fontSize: Double = UserDefaults.standard.object(forKey: "fontSize") as? Double ?? 13 {
    didSet { UserDefaults.standard.set(fontSize, forKey: "fontSize") }
  }

  /// The font stickies are drawn in, proportional or monospaced, at a
  /// size kept between 8 and 72 points.
  func textFont(monospaced: Bool) -> NSFont {
    let size = CGFloat(min(max(fontSize, 8), 72))
    return monospaced
      ? .monospacedSystemFont(ofSize: size, weight: .regular)
      : .systemFont(ofSize: size)
  }

  public init() {}

  /// Opens every registered account.  Every call waits for the same
  /// load, so whichever caller comes first, all find the accounts open.
  public func load() async {
    if loading == nil {
      accountNames = registry.names()
      loading = Task {
        for name in accountNames {
          do {
            guard let token = try TokenStore.token(for: name) else { throw AppModelError.noToken(name) }
            try await open(name: name, token: token)
          } catch {
            loadFailures[name] = error.localizedDescription
          }
        }
      }
    }
    await loading?.value
  }

  private func open(name: String, token: String) async throws {
    let account = try await NoteAccount.open(token: token, directory: PostiesFiles.directory(forAccount: name))
    let model = AccountModel(name: name, account: account)
    // The notes are read before the account is listed, so that stickies
    // reopened at launch have their notes to show.
    await model.reload()
    model.onReload = { [weak self] in self?.closeVanishedStickies(of: name) }
    model.start()
    accounts.append(model)
    sortAccounts()
  }

  private func sortAccounts() {
    let order = Dictionary(uniqueKeysWithValues: accountNames.enumerated().map { ($1, $0) })
    accounts.sort { order[$0.name, default: .max] < order[$1.name, default: .max] }
  }

  /// Moves accounts in the order, as `Array.move(fromOffsets:toOffset:)`
  /// does, and saves the new order.
  public func moveAccounts(fromOffsets source: IndexSet, toOffset destination: Int) {
    accountNames.move(fromOffsets: source, toOffset: destination)
    sortAccounts()
    do {
      try registry.save(accountNames)
    } catch {
      report(error)
    }
  }

  public func account(named name: String) -> AccountModel? {
    accounts.first { $0.name == name }
  }

  /// Adds an account.  The token is checked with the server before
  /// anything is saved, unless a database for that name is already
  /// on disk, say from the command-line tool.
  public func addAccount(name: String, token: String) async throws {
    let name = name.trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty, !name.contains("/") else { throw AppModelError.badName }
    guard !registry.names().contains(name) else { throw AppModelError.duplicateName(name) }
    try await open(name: name, token: token)
    try TokenStore.setToken(token, for: name)
    accountNames.append(name)
    try registry.save(accountNames)
    loadFailures[name] = nil
  }

  /// Forgets an account: its token, its mirror and its stickies.  The
  /// notes on the server are untouched.
  public func removeAccount(named name: String) throws {
    for (ref, controller) in stickyWindows where ref.account == name {
      controller.close()
    }
    if let model = account(named: name) {
      model.stop()
      accounts.removeAll { $0 === model }
    }
    loadFailures[name] = nil
    try TokenStore.removeToken(for: name)
    accountNames.removeAll { $0 == name }
    try registry.save(accountNames)
    try? FileManager.default.removeItem(at: PostiesFiles.directory(forAccount: name))
  }

  public func note(for ref: StickyRef) -> Note? {
    account(named: ref.account)?.note(ref.key)
  }

  // MARK: - Stickies

  /// Reopens the stickies open at last quit, across every account.
  public func restoreStickies() async {
    for account in accounts {
      let keys = (try? await account.account.stickies.openKeys()) ?? []
      for key in keys where account.note(key) != nil {
        await showSticky(StickyRef(account: account.name, key: key))
      }
    }
  }

  /// Shows a note as a sticky, bringing its window forward if it is
  /// already open, and remembers that it is open.
  public func openSticky(_ ref: StickyRef) {
    guard let account = account(named: ref.account) else { return }
    Task {
      try? await account.account.stickies.setOpen(ref.key, true)
      await showSticky(ref)
    }
  }

  /// Shows a sticky's window, making it if need be.  With `focusingBody`,
  /// the cursor is put in the body, ready to type.
  private func showSticky(_ ref: StickyRef, focusingBody: Bool = false) async {
    if let controller = stickyWindows[ref] {
      controller.show()
      return
    }
    guard let account = account(named: ref.account), !opening.contains(ref) else { return }
    opening.insert(ref)
    defer { opening.remove(ref) }
    let layout = (try? await account.account.stickies.layout(ref.key)) ?? StickyLayout()
    let controller = StickyWindowController(
      ref: ref, layout: layout, model: self, cascadeIndex: stickyWindows.count
    )
    controller.focusesBody = focusingBody
    stickyWindows[ref] = controller
    controller.show()
  }

  // MARK: - New stickies, and moving them

  /// The account new stickies are made in, by name, or `nil` for the
  /// first account.  It is this Mac's preference.
  public var defaultAccountName: String? = UserDefaults.standard.string(forKey: "defaultAccount") {
    didSet { UserDefaults.standard.set(defaultAccountName, forKey: "defaultAccount") }
  }

  /// The account new stickies are made in: the one chosen, if it is
  /// still set up, or else the first.
  public var defaultAccount: AccountModel? {
    defaultAccountName.flatMap(account(named:)) ?? accounts.first
  }

  /// Opens a draft sticky, waiting for a title, for a note in the account
  /// named or else the default account.  No note is made until it has a
  /// title; see `commitDraft`.
  public func newSticky(in accountName: String? = nil) {
    guard defaultAccount != nil else {
      report(AppModelError.noAccounts)
      return
    }
    let controller = StickyWindowController(
      ref: nil, layout: StickyLayout(), model: self,
      cascadeIndex: stickyWindows.count + drafts.count
    )
    controller.draftAccount = accountName
    drafts.append(controller)
    controller.show()
  }

  /// Makes a draft sticky's note, in the account it was opened for or else
  /// the default account, with the title it was given, and makes the draft
  /// an ordinary sticky.
  func commitDraft(_ controller: StickyWindowController, title: String) {
    let id = ObjectIdentifier(controller)
    guard controller.isDraft, controller.window.isVisible, !committing.contains(id) else { return }
    committing.insert(id)
    Task {
      defer { committing.remove(id) }
      do {
        guard let account = controller.draftAccount.flatMap(account(named:)) ?? defaultAccount else {
          throw AppModelError.noAccounts
        }
        let key = try await account.account.create(title: title, html: "")
        // The note is read in before the window shows it, so that the
        // window is not closed at once as showing a note that is gone.
        await account.reload()
        try await account.account.stickies.setOpen(key, true)
        let ref = StickyRef(account: account.name, key: key)
        drafts.removeAll { $0 === controller }
        stickyWindows[ref] = controller
        controller.becomeSticky(ref)
      } catch {
        report(error)
      }
    }
  }

  /// Moves a sticky's note to another account, keeping its layout here.
  ///
  /// The accounts may belong to different Fastmail customers, so there is
  /// no server-side move: the note is copied and the original destroyed.
  /// The original is destroyed only once the server has the copy, so a
  /// move that fails, offline say, leaves the note where it was.
  public func move(_ ref: StickyRef, to targetName: String) {
    guard let source = account(named: ref.account), let target = account(named: targetName),
          source !== target else { return }
    Task {
      do {
        await stickyWindows[ref]?.editor?.flush()
        guard let note = try await source.account.note(key: ref.key) else { return }
        let layout = try await source.account.stickies.layout(ref.key)
        let html = note.isHTML ? note.body : RichText(plainText: note.body).html
        let key = try await target.account.create(title: note.title, html: html)

        var failure = ""
        do { try await target.account.sync() } catch { failure = error.localizedDescription }
        guard try await target.account.note(key: key)?.id != nil else {
          // Never pushed, so destroying it here just forgets it.
          try? await target.account.engine.destroy(key)
          throw AppModelError.moveNotSaved(targetName, failure)
        }

        try await target.account.stickies.setLayout(key, layout)
        try await target.account.stickies.setOpen(key, true)
        await target.reload()
        stickyWindows[ref]?.close()
        try await source.account.destroy(note)
        await showSticky(StickyRef(account: targetName, key: key))
        Task { try? await source.account.sync() }
      } catch {
        report(error)
      }
    }
  }

  /// Tells the user of an error from something they asked for.
  func report(_ error: any Error) {
    let alert = NSAlert(error: error)
    alert.runModal()
  }

  /// Called as a sticky's window closes.  A draft is simply forgotten.
  /// Otherwise, unless the app is quitting, or the note is gone, the sticky
  /// is remembered as closed.
  func stickyDidClose(_ controller: StickyWindowController) {
    guard let ref = controller.ref else {
      drafts.removeAll { $0 === controller }
      return
    }
    stickyWindows[ref] = nil
    guard !isTerminating, let account = account(named: ref.account), account.note(ref.key) != nil else { return }
    Task { try? await account.account.stickies.setOpen(ref.key, false) }
  }

  /// Closes the stickies of an account's notes that no longer exist.
  /// Their rows went with the notes.
  private func closeVanishedStickies(of name: String) {
    guard let account = account(named: name) else { return }
    for (ref, controller) in stickyWindows where ref.account == name && account.note(ref.key) == nil {
      controller.close()
    }
  }

  func saveLayout(_ layout: StickyLayout, of ref: StickyRef) async {
    try? await account(named: ref.account)?.account.stickies.setLayout(ref.key, layout)
  }

  // MARK: - Editing notes

  /// Recolors a sticky by rewriting its note's title.
  public func setColor(_ color: StickyColor, of ref: StickyRef) {
    guard let account = account(named: ref.account), let note = account.note(ref.key) else { return }
    let title = color.applied(to: note.title)
    guard title != note.title else { return }
    Task { try? await account.account.setTitle(title, of: note) }
  }

  /// Replaces a sticky's note's body with HTML.
  func setBody(_ html: String, of ref: StickyRef) async {
    guard let account = account(named: ref.account), let note = account.note(ref.key) else { return }
    try? await account.account.setBody(html: html, of: note)
  }

  /// Saves every sticky's unsaved edits.
  func flushEdits() async {
    for controller in stickyWindows.values {
      await controller.editor?.flush()
    }
  }

  /// Retitles a sticky's note, as shown without its color emoji, keeping
  /// its color.
  public func rename(_ ref: StickyRef, showing shown: String) {
    guard let account = account(named: ref.account), let note = account.note(ref.key) else { return }
    let title = StickyColor.parse(title: note.title).color.title(showing: shown)
    guard title != note.title else { return }
    Task { try? await account.account.setTitle(title, of: note) }
  }
}

/// One account's notes, kept current from its mirror while it syncs.
@MainActor @Observable
public final class AccountModel: Identifiable {
  public let name: String
  nonisolated public var id: String { name }
  /// Most recently saved first.
  public private(set) var notes: [Note] = []
  /// The last sync failure, if the most recent sync failed.
  public private(set) var syncFailure: String?
  @ObservationIgnored let account: NoteAccount
  /// Called after every reload of the notes.
  @ObservationIgnored var onReload: (@MainActor () -> Void)?
  @ObservationIgnored private var tasks: [Task<Void, Never>] = []

  init(name: String, account: NoteAccount) {
    self.name = name
    self.account = account
  }

  public func note(_ key: LocalKey) -> Note? {
    notes.first { $0.key == key }
  }

  /// Loads the notes and keeps them current: every change set reloads
  /// them all, which is cheap at the scale of a few hundred notes.
  func start() {
    let engine = account.engine
    tasks.append(Task { [weak self] in
      let changes = await engine.changes()
      await self?.reload()
      for await _ in changes { await self?.reload() }
    })
    tasks.append(Task {
      // Push keeps the mirror current; the poll is a backstop for a push
      // connection that has quietly died.
      await engine.run(pollInterval: .seconds(300))
    })
    tasks.append(Task { [weak self] in
      // A sync failure is recorded in the engine's status rather than
      // thrown from its run loop, so it's read from there.
      while !Task.isCancelled {
        if let status = try? await engine.currentStatus() {
          self?.syncFailure = status.lastFailure
        }
        try? await Task.sleep(for: .seconds(2))
      }
    })
  }

  func stop() {
    tasks.forEach { $0.cancel() }
    tasks = []
  }

  func reload() async {
    guard let notes = try? await account.notes() else { return }
    self.notes = notes
    onReload?()
  }
}

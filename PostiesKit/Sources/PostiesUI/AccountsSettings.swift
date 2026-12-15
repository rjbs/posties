import SwiftUI

/// The accounts pane of Settings: the accounts set up, and a form to add
/// one by name and API token.
struct AccountsSettings: View {
  @Environment(AppModel.self) private var model
  @State private var name = ""
  @State private var token = ""
  @State private var adding = false
  @State private var addFailure: String?
  @State private var removing: String?

  var body: some View {
    Form {
      Section("Accounts") {
        if allNames.isEmpty {
          Text("None yet.").foregroundStyle(.secondary)
        }
        ForEach(allNames, id: \.self) { name in
          HStack {
            Text(name)
            if let failure = model.loadFailures[name] {
              Text(failure).foregroundStyle(.red).font(.caption)
            }
            Spacer()
            Button("Remove…") { removing = name }
          }
        }
      }

      if model.accounts.count > 1 {
        Section {
          Picker("New stickies go to", selection: Binding(
            get: { model.defaultAccount?.name ?? "" },
            set: { model.defaultAccountName = $0 }
          )) {
            ForEach(model.accounts) { account in
              Text(account.name).tag(account.name)
            }
          }
        }
      }

      Section("Add an Account") {
        TextField("Name", text: $name, prompt: Text("Personal"))
        SecureField("API token", text: $token)
        HStack {
          if let addFailure {
            Text(addFailure).foregroundStyle(.red).font(.caption)
          }
          Spacer()
          if adding { ProgressView().controlSize(.small) }
          Button("Add") { add() }
            .disabled(adding || name.isEmpty || token.isEmpty)
        }
      }
    }
    .formStyle(.grouped)
    .frame(width: 440)
    .task { await model.load() }
    .confirmationDialog(
      "Remove \(removing ?? "")?",
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
    ) {
      Button("Remove", role: .destructive) {
        if let removing { try? model.removeAccount(named: removing) }
      }
    } message: {
      Text("Its token and its stickies are forgotten.  Its notes stay in Fastmail.")
    }
  }

  private var allNames: [String] {
    model.accounts.map(\.name) + model.loadFailures.keys.sorted()
  }

  private func add() {
    adding = true
    addFailure = nil
    Task {
      do {
        try await model.addAccount(name: name, token: token)
        name = ""
        token = ""
      } catch {
        addFailure = error.localizedDescription
      }
      adding = false
    }
  }
}

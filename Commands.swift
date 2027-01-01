import SwiftUI

struct CommandRow: Equatable {
  let label: String
  let detail: String
  let action: Action

  enum Action: Equatable {
    case complete(String)
    case provider(Provider)
    case model(String)
    case effort(String)
    case scope(Scope, String)
    case choose
    case open(URL)
    case fill(String)
    case clear
  }
  init(_ label: String, _ detail: String, _ action: Action) {
    self.label = label
    self.detail = detail
    self.action = action
  }
}

enum SlashMenu {
  static func rows(
    for input: String, provider: Provider, models: [String], selected: String,
    levels: [String], effort: String
  ) -> [CommandRow] {
    guard input.hasPrefix("/") else { return [] }
    let pieces = input.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
    let op = pieces.first?.lowercased() ?? "/"
    let arg =
      pieces.count > 1 ? String(pieces[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
    let key = arg.lowercased()
    func match(_ name: String) -> Bool { key.isEmpty || name.lowercased().contains(key) }
    switch op {
    case "/agent":
      return Provider.allCases.filter { match($0.rawValue) }.map {
        CommandRow($0.rawValue, provider == $0 ? "Selected" : $0.binary, .provider($0))
      }
    case "/gpt", "/claude", "/agy":
      guard let chosen = Provider.allCases.first(where: { "/" + $0.rawValue.lowercased() == op })
      else { return [] }
      return [CommandRow(chosen.rawValue, "Switch agent", .provider(chosen))]
    case "/model":
      var result = ([""] + models).filter { match($0.isEmpty ? "default" : $0) }.map {
        CommandRow(
          $0.isEmpty ? "default" : $0, $0 == selected ? "Selected" : provider.rawValue, .model($0))
      }
      if !arg.isEmpty && !arg.hasPrefix("-") && arg.count <= 160 && key != "default"
        && !models.contains(where: { $0.lowercased() == key })
      {
        result.append(CommandRow(arg, "Custom model ID", .model(arg)))
      }
      return result
    case "/effort":
      return ([""] + levels).filter { match($0.isEmpty ? "default" : $0) }.map {
        CommandRow(
          $0.isEmpty ? "default" : $0, $0 == effort ? "Selected" : "Reasoning effort", .effort($0))
      }
    case "/pages":
      return [
        CommandRow(
          "/pages " + arg, arg.isEmpty ? "PDF pages, e.g. 2-5" : "Use these pages",
          .scope(.pages, arg))
      ]
    case "/quote": return [CommandRow("/quote", "Paste an excerpt", .scope(.excerpt, arg))]
    case "/full": return [CommandRow("/full", "Use full text", .scope(.full, ""))]
    case "/open":
      if arg.hasPrefix("/") || arg.hasPrefix("~/") {
        let url = URL(fileURLWithPath: (arg as NSString).expandingTildeInPath)
        guard url.pathExtension.lowercased() == "pdf" else { return [] }
        return [CommandRow(url.lastPathComponent, "Open local PDF", .open(url))]
      }
      return [CommandRow("/open", "Choose PDF", .choose)]
    default:
      let root = [
        CommandRow("/model", "Choose a \(provider.rawValue) model", .complete("/model ")),
        CommandRow("/effort", "Reasoning effort", .complete("/effort ")),
        CommandRow("/agent", "GPT · Claude · agy", .complete("/agent ")),
        CommandRow("/pages", "PDF pages, e.g. 2-5", .scope(.pages, "")),
        CommandRow("/quote", "Excerpt", .scope(.excerpt, "")),
        CommandRow("/full", "Use full text", .scope(.full, "")),
        CommandRow("/open", "Choose PDF", .choose),
        CommandRow(
          "/summary", "Summarize",
          .fill(
            "Explain the research question, the core method and how it differs from previous work in plain language."
          )),
        CommandRow(
          "/evidence", "Compare baselines",
          .fill("Compare the main experiments, baselines, metrics and results. Cite the PDF pages.")
        ),
        CommandRow(
          "/limits", "Review limitations",
          .fill(
            "Which conclusions are supported by the evidence? What remains untested? Cite the PDF pages."
          )),
        CommandRow("/clear", "Clear this conversation…", .clear),
      ]
      return root.filter { $0.label.hasPrefix(op) }
    }
  }
}

@MainActor
extension Library {
  var commandRows: [CommandRow] {
    guard draft.hasPrefix("/") else { return [] }
    return SlashMenu.rows(
      for: draft, provider: provider, models: choices, selected: model, levels: effortOptions,
      effort: effort)
  }
  func beginCommand(_ text: String = "/") {
    guard !busy else { return }
    if !draft.hasPrefix("/") { savedDraft = draft }
    draft = text
    focusRequest = UUID()
  }
  func dismissCommand() {
    draft = savedDraft
    savedDraft = ""
    focusRequest = UUID()
  }
  func applyCommand(_ index: Int) {
    let items = commandRows
    guard items.indices.contains(index), !busy else { return }
    let action = items[index].action
    if case .complete(let prefix) = action {
      draft = prefix
      focusRequest = UUID()
      return
    }
    dismissCommand()
    message = ""
    switch action {
    case .provider(let value): provider = value
    case .model(let value):
      if value.isEmpty || (modelList[provider] ?? []).contains(value) {
        choice = value
      } else {
        manual = value
        choice = Self.customID
      }
    case .effort(let value): effort = value
    case .scope(let value, let arg):
      scope = value
      if value == .pages { pages = arg }
      if value == .excerpt && !arg.isEmpty { excerpt = arg }
    case .choose: choose()
    case .open(let url): receive(url)
    case .fill(let text): draft = text
    case .clear: confirmClear = true
    case .complete: break
    }
  }
  func handleKey(_ event: NSEvent) -> Bool {
    guard draft.hasPrefix("/"), !busy, promptActive,
      event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
      (event.window?.firstResponder as? NSTextView)?.hasMarkedText() != true
    else { return false }
    let n = commandRows.count
    switch event.keyCode {
    case 125: if n > 0 { cursor = (cursor + 1) % n }
    case 126: if n > 0 { cursor = (cursor + n - 1) % n }
    case 36, 76, 48: applyCommand(cursor)
    case 53: dismissCommand()
    default: return false
    }
    return true
  }
}

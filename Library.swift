import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class Library: ObservableObject {
  @Published var paper: Paper?
  @Published var recent: [Paper] = []
  @Published var incoming: Paper?
  @Published var watching = !UserDefaults.standard.bool(forKey: "paused") {
    didSet {
      UserDefaults.standard.set(!watching, forKey: "paused")
      configureWatcher()
    }
  }
  @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
  @Published var folderProblem = false
  @Published var message = ""
  @Published var draft = "" {
    didSet {
      cursor = 0
      if !draft.hasPrefix("/") && !oldValue.hasPrefix("/") { savedDraft = "" }
    }
  }
  @Published var cursor = 0
  @Published var focusRequest = UUID()
  @Published var confirmClear = false
  var savedDraft = ""
  var promptActive = false
  @Published var scope: Scope = .full
  @Published var pages = ""
  @Published var excerpt = ""
  @Published var provider =
    Provider(rawValue: UserDefaults.standard.string(forKey: "provider") ?? "") ?? .gpt
  {
    didSet {
      UserDefaults.standard.set(provider.rawValue, forKey: "provider")
      message = ""
    }
  }
  @Published var modelList: [Provider: [String]] = [
    .gpt: Provider.gpt.models, .claude: Provider.claude.models,
  ]
  @Published var models: [Provider: String] = [:]
  @Published var custom: [Provider: String] = [:]
  @Published private var effortChoices =
    UserDefaults.standard.dictionary(forKey: "effortByModel") as? [String: String] ?? [:]
  @Published var agyLoading = false
  @Published private var history: [String: [Turn]] = [:]
  @Published var busy = false
  private var request: Task<String, Error>?
  private var token = UUID()
  private var source: DispatchSourceFileSystemObject?
  private var retry: DispatchWorkItem?
  private var tracker: DownloadTracker?
  var showPanel: (Bool) -> Void = { _ in }
  let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
    "Downloads")
  static let customID = "::manual::"

  init() {
    for provider in Provider.allCases {
      models[provider] = UserDefaults.standard.string(forKey: "model." + provider.binary) ?? ""
      custom[provider] = UserDefaults.standard.string(forKey: "custom." + provider.binary) ?? ""
    }
  }
  var choice: String {
    get { models[provider] ?? "" }
    set {
      models[provider] = newValue
      UserDefaults.standard.set(newValue, forKey: "model." + provider.binary)
      message = ""
    }
  }
  var manual: String {
    get { custom[provider] ?? "" }
    set {
      custom[provider] = newValue
      UserDefaults.standard.set(newValue, forKey: "custom." + provider.binary)
    }
  }
  var model: String {
    choice == Self.customID ? manual.trimmingCharacters(in: .whitespacesAndNewlines) : choice
  }
  var effortOptions: [String] { provider.efforts(for: model) }
  private var effortKey: String { provider.binary + "|" + model }
  var effort: String {
    get {
      let value = effortChoices[effortKey] ?? ""
      return effortOptions.contains(value) ? value : ""
    }
    set {
      effortChoices[effortKey] = newValue
      UserDefaults.standard.set(effortChoices, forKey: "effortByModel")
      message = ""
    }
  }
  var choices: [String] {
    var options = modelList[provider] ?? []
    if !choice.isEmpty && choice != Self.customID && !options.contains(choice) {
      options.insert(choice, at: 0)
    }
    return options
  }
  var threadID: String { (paper?.id ?? "") + "/" + provider.binary }
  var turns: [Turn] { history[threadID] ?? [] }
  func clear() {
    history[threadID] = nil
    message = ""
  }

  func loadAgyModels() {
    guard !agyLoading else { return }
    agyLoading = true
    Task {
      defer { agyLoading = false }
      do {
        let items = try await Task.detached {
          try Provider.agy.run(["models"], timeout: 22)
        }.value
        let list = items.split(separator: "\n").compactMap { line -> String? in
          let name = line.trimmingCharacters(in: CharacterSet(charactersIn: " -*•\t\r"))
          guard
            name.range(
              of: #"^(gemini|claude|gpt|g[0-9]|glm|qwen|deepseek|ag[y-])"#,
              options: [.regularExpression, .caseInsensitive]) != nil,
            name.count < 120
          else { return nil }
          return name.components(separatedBy: "  ")[0].components(separatedBy: "\t")[0]
        }
        modelList[.agy] = list.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        if list.isEmpty && provider == .agy {
          message = "No models found. Use the default or enter an ID from agy models."
        }
      } catch { if provider == .agy { message = error.localizedDescription } }
    }
  }

  func setLogin(_ enabled: Bool) {
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
      if SMAppService.mainApp.status == .requiresApproval {
        SMAppService.openSystemSettingsLoginItems()
      }
    } catch { message = "Add PaperSide in System Settings → General → Login Items & Extensions." }
    launchAtLogin = SMAppService.mainApp.status == .enabled
  }

  func configureWatcher() {
    source?.cancel()
    source = nil
    retry?.cancel()
    tracker = nil
    folderProblem = false
    guard watching else { return }
    tracker = DownloadTracker(directory: downloads)
    let fd = Darwin.open(downloads.path, O_EVTONLY | O_CLOEXEC)
    guard fd >= 0 else {
      folderProblem = true
      return
    }
    let stream = DispatchSource.makeFileSystemObjectSource(
      fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
    stream.setEventHandler { [weak self] in self?.scan() }
    stream.setCancelHandler { Darwin.close(fd) }
    source = stream
    stream.resume()
    scan()
  }

  private func scan() {
    retry?.cancel()
    do {
      for url in try tracker?.scan() ?? [] { receive(url, automatic: true) }
      folderProblem = false
    } catch { folderProblem = true }
    if tracker?.needsRetry == true {
      let work = DispatchWorkItem { [weak self] in self?.scan() }
      retry = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }
  }

  func choose() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf]
    panel.allowsMultipleSelection = false
    panel.directoryURL = downloads
    if panel.runModal() == .OK, let url = panel.url { receive(url) }
  }

  func receive(_ url: URL, automatic: Bool = false) {
    do {
      let file = try Paper(url)
      recent.removeAll { $0.id == file.id }
      recent.insert(file, at: 0)
      if recent.count > 20 { recent.removeLast() }
      if busy || (automatic && (!draft.isEmpty || !excerpt.isEmpty)) {
        incoming = file
        preview(file)
      } else {
        select(file)
      }
    } catch {
      message = error.localizedDescription
      if automatic { previewURL(url) }
      showPanel(false)
    }
  }

  func select(_ file: Paper) {
    guard !busy else { return }
    if paper?.id != file.id {
      pages = ""
      excerpt = ""
      draft = ""
      savedDraft = ""
      scope = .full
    }
    incoming = nil
    paper = file
    message = ""
    preview(file)
    showPanel(false)
  }

  func preview(_ file: Paper) { previewURL(file.url) }
  private func previewURL(_ url: URL) {
    let app = URL(fileURLWithPath: "/System/Applications/Preview.app")
    NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) {
      [weak self] _, error in
      if error != nil {
        DispatchQueue.main.async {
          self?.message = "Could not open Preview. Check the file location."
        }
      }
    }
  }

  func cancel() {
    token = UUID()
    request?.cancel()
    request = nil
    busy = false
    message = "Stopped. Your question is still in the input field."
  }

  func ask() {
    if draft.hasPrefix("/") {
      applyCommand(cursor)
      return
    }
    guard let paper, !busy else { return }
    let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !question.isEmpty else { return }
    guard question.count <= 8000 else {
      message = "Limit questions to 8,000 characters. Use /quote for longer excerpts."
      return
    }
    let model = model
    let effort = effort
    let provider = provider
    let pages = pages
    let excerpt = excerpt
    let scope = scope
    guard choice != Self.customID || !model.isEmpty else {
      message = "Enter a model name."
      return
    }
    let key = threadID
    let label =
      provider.rawValue + " · " + (model.isEmpty ? "Default" : model) + " · "
      + (effort.isEmpty ? "Auto" : effort)
    let range = scope == .pages ? "p. " + pages : scope.rawValue
    let past = turns.filter { $0.scope == range }
    message = ""
    busy = true
    let id = UUID()
    token = id
    let job = Task.detached(priority: .userInitiated) {
      let text = try paper.extract(scope, pages: pages, excerpt: excerpt)
      let prompt = questionPrompt(question, text: text, history: scope == .excerpt ? [] : past)
      return try provider.answer(model: model, effort: effort, prompt: prompt)
    }
    request = job
    Task {
      let result = await job.result
      guard token == id else { return }
      busy = false
      request = nil
      switch result {
      case .success(let answer):
        history[key, default: []].append(
          Turn(question: question, answer: answer, model: label, scope: range))
        draft = ""
      case .failure(let error):
        message = error.localizedDescription
      }
    }
  }
}

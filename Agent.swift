import Foundation

enum Provider: String, CaseIterable {
  case gpt = "GPT"
  case claude = "Claude"
  case agy = "agy"
  var binary: String { self == .gpt ? "codex" : rawValue.lowercased() }

  static let home = FileManager.default.homeDirectoryForCurrentUser
  static var searchPaths: [String] {
    let nvm = home.appendingPathComponent(".nvm/versions/node")
    let versions = ((try? FileManager.default.contentsOfDirectory(atPath: nvm.path)) ?? [])
      .filter { $0.hasPrefix("v") }.sorted {
        $0.compare($1, options: .numeric) == .orderedDescending
      }
    return [home.path + "/.local/bin"] + versions.map { nvm.path + "/" + $0 + "/bin" } + [
      "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
    ]
  }

  var executable: URL? {
    for path in Self.searchPaths {
      let url = URL(fileURLWithPath: path).appendingPathComponent(binary)
      if FileManager.default.isExecutableFile(atPath: url.path) { return url }
    }
    return nil
  }

  private static let codexMenu: [(id: String, levels: [String])] = {
    guard let data = try? Data(contentsOf: home.appendingPathComponent(".codex/models_cache.json")),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let entries = root["models"] as? [[String: Any]]
    else { return [] }
    return entries.compactMap { row in
      guard row["visibility"] as? String == "list", let s = row["slug"] as? String,
        s.hasPrefix("gpt-")
      else { return nil }
      let levels = row["supported_reasoning_levels"] as? [[String: Any]] ?? []
      return (s, levels.compactMap { $0["effort"] as? String })
    }
  }()

  var models: [String] {
    if self == .claude { return ["sonnet", "opus", "haiku", "fable"] }
    return self == .gpt ? Self.codexMenu.map(\.id) : []
  }

  func efforts(for model: String) -> [String] {
    let standard = ["low", "medium", "high", "xhigh", "max"]
    if self == .agy { return ["none"] + standard }
    if self == .claude && (model.contains("4-6") || model.contains("4.6")) {
      return standard.filter { $0 != "xhigh" }
    }
    if self == .gpt, let item = Self.codexMenu.first(where: { $0.id == model }),
      !item.levels.isEmpty
    {
      return item.levels
    }
    return standard
  }

  func request(model: String, effort: String, prompt: String) throws -> ([String], Data) {
    let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !id.hasPrefix("-"), id.count <= 160,
      !id.contains(where: { $0.isNewline || $0.asciiValue == 0 })
    else {
      throw PaperError("Enter a valid model ID.")
    }
    guard effort.isEmpty || efforts(for: id).contains(effort) else {
      throw PaperError("Choose a supported effort level.")
    }
    var selection = id.isEmpty ? [] : ["--model", id]
    if !effort.isEmpty { selection += ["--effort", effort] }
    switch self {
    case .gpt:
      var args = [
        "exec", "--ephemeral", "--skip-git-repo-check", "--ignore-user-config",
        "--sandbox", "read-only", "--web-search", "disabled", "--no-read-memories",
        "--no-subagents", "--color", "never",
      ]
      for feature in ["shell_tool", "apps", "plugins", "hooks", "unified_exec"] {
        args += ["--disable", feature]
      }
      return (args + selection + ["-"], Data(prompt.utf8))
    case .claude:
      return (
        [
          "-p", "--safe-mode", "--output-format", "text", "--tools", "", "--strict-mcp-config",
          "--disable-slash-commands", "--no-session-persistence",
        ] + selection, Data(prompt.utf8)
      )
    case .agy:
      let settings =
        #"{"permissions":{"deny":["command(*)","read_file(/)","write_file(/)","read_url(*)","mcp(*)","mcp(*/*)"]}}"#
      let args = [
        "--no-server", "--mode", "plan", "--disable-slash-commands", "--settings", settings,
        "--print-timeout", "570s", "--input-format", "stream-json", "--output-format",
        "stream-json",
      ]
      let obj: [String: Any] = ["event": "user", "message": ["content": prompt]]
      return (args + selection, try JSONSerialization.data(withJSONObject: obj) + Data([10]))
    }
  }

  func parse(_ output: String) throws -> String {
    let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
    if self != .agy {
      guard !trimmed.isEmpty else {
        throw PaperError("No text returned. Check your login and model ID.")
      }
      return trimmed
    }
    for line in trimmed.split(separator: "\n").reversed() {
      guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
        obj["event"] as? String == "result"
      else { continue }
      let result = (obj["result"] as? [String: Any]) ?? obj
      guard result["error"] == nil || result["error"] is NSNull,
        let value = result["response"] as? String, !value.isEmpty
      else { break }
      return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    throw PaperError("No valid agy answer. Check agy login, model ID and quota.")
  }

  func errorHint(_ detail: String) -> PaperError {
    let t = detail.lowercased()
    if t.contains("not logged") || t.contains("login") || t.contains("unauthorized")
      || t.contains("authentication") || t.contains("sign in")
    {
      let auth = self == .claude ? "claude auth login" : binary + " login"
      return PaperError("Run \(auth) in Terminal, then try again.")
    }
    if t.contains("effort") && (t.contains("invalid") || t.contains("support")) {
      return PaperError("Unsupported effort. Try /effort default or a different level.")
    }
    if t.contains("quota") || t.contains("rate limit") || t.contains("usage limit") {
      return PaperError("Usage limit reached. Try again later or change models.")
    }
    if t.contains("model")
      && (t.contains("not found") || t.contains("not supported") || t.contains("invalid")
        || t.contains("unavailable"))
    {
      return PaperError("Model unavailable. Try /model default or another model.")
    }
    if t.contains("network") || t.contains("connect") || t.contains("timed out") {
      return PaperError("Cannot reach \(rawValue). Check your connection and login.")
    }
    return PaperError(
      "\(rawValue) failed. Check \(binary) in Terminal for sign-in, version and quota.")
  }

  func answer(model: String, effort: String, prompt: String) throws -> String {
    let (args, data) = try request(model: model, effort: effort, prompt: prompt)
    let s = try run(args, input: data, timeout: 600)
    return try parse(s)
  }

  // Run off the main thread. No prompt in command-line arguments. A fresh private
  // working directory per invocation avoids sharing project files with the CLI.
  func run(
    _ args: [String], input: Data = Data(), timeout: TimeInterval = 180, override: URL? = nil
  ) throws -> String {
    guard let exe = override ?? executable else {
      throw PaperError("Install \(binary) or switch agents with /agent.")
    }
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("paper-\(UUID())")
    try fm.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: dir) }
    let p = Process()
    p.executableURL = exe
    p.arguments = args
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = Self.searchPaths.joined(separator: ":")
    env["NO_COLOR"] = "1"
    env["PWD"] = dir.path
    p.environment = env
    p.currentDirectoryURL = dir
    // Use unlinked, private file descriptors, so no pipe deadlocks or visible
    // prompt files even when a provider exits without reading its input.
    func descriptor() throws -> FileHandle {
      let file = dir.appendingPathComponent(UUID().uuidString)
      let fd = Darwin.open(file.path, O_CREAT | O_EXCL | O_RDWR | O_CLOEXEC, 0o600)
      guard fd >= 0 else { throw PaperError("Could not create temporary storage.") }
      let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
      try fm.removeItem(at: file)
      return handle
    }
    let stdin = try descriptor()
    let stdout = try descriptor()
    let stderr = try descriptor()
    defer {
      try? stdin.close()
      try? stdout.close()
      try? stderr.close()
    }
    try stdin.write(contentsOf: input)
    try stdin.seek(toOffset: 0)
    p.standardInput = stdin
    p.standardOutput = stdout
    p.standardError = stderr
    try Task.checkCancellation()
    try p.run()
    let start = ProcessInfo.processInfo.systemUptime
    while p.isRunning {
      if Task.isCancelled || ProcessInfo.processInfo.systemUptime - start > timeout {
        let pid = p.processIdentifier
        let target = getpgid(pid) == pid ? -pid : pid
        kill(target, SIGTERM)
        for _ in 0..<10 where p.isRunning { Thread.sleep(forTimeInterval: 0.05) }
        if p.isRunning { kill(target, SIGKILL) }
        p.waitUntilExit()
        try Task.checkCancellation()
        throw PaperError("Request timed out. Try fewer pages or another model.")
      }
      Thread.sleep(forTimeInterval: 0.08)
    }
    p.waitUntilExit()
    try Task.checkCancellation()
    func read(_ file: FileHandle) throws -> String {
      try file.seek(toOffset: 0)
      return String(decoding: try file.read(upToCount: 8_000_000) ?? Data(), as: UTF8.self)
    }
    let out = try read(stdout)
    guard p.terminationStatus == 0 else { throw errorHint(try read(stderr) + out) }
    return out
  }
}

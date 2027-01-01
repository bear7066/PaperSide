import CoreText
import Foundation
import PDFKit

let fm = FileManager.default
let dir = fm.temporaryDirectory.appendingPathComponent("PaperSideTest-\(UUID())")
try fm.createDirectory(at: dir, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: dir) }

func check(_ condition: @autoclosure () throws -> Bool, line: Int = #line) throws {
  if try !condition() { fatalError("Check failed at line \(line)") }
}
func mustFail<T>(_ body: () throws -> T, line: Int = #line) {
  do {
    _ = try body()
    fatalError("Expected error at line \(line)")
  } catch {}
}

// A local fixture keeps the tests independent of external files and accounts.
let sample = dir.appendingPathComponent("sample.pdf")
func generatePDF(_ url: URL) throws {
  var bounds = CGRect(x: 0, y: 0, width: 320, height: 200)
  guard let context = CGContext(url as CFURL, mediaBox: &bounds, nil) else {
    throw PaperError("Cannot create PDF")
  }
  context.beginPDFPage(nil)
  let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
  let line = NSAttributedString(string: "PaperSide sample", attributes: [.font: font])
  context.textPosition = CGPoint(x: 32, y: 110)
  CTLineDraw(CTLineCreateWithAttributedString(line), context)
  context.endPDFPage()
  context.closePDF()
}
try generatePDF(sample)
let first = try Paper(sample)
let onePage = try first.extract(.pages, pages: "1", excerpt: "")
try check(onePage.contains("[PDF p.1]") && onePage.contains("PaperSide sample"))
let pdf = PDFDocument()
for _ in 1...3 { pdf.insert(PDFDocument(url: sample)!.page(at: 0)!, at: 0) }
let fixture = dir.appendingPathComponent("old.pdf")
try check(pdf.write(to: fixture))
let document = try Paper(fixture)
let text = try document.extract(.pages, pages: "2–3,2", excerpt: "")
try check(!text.contains("p.1]") && text.contains("p.2]") && text.contains("p.3]"))
try check(try Paper.indices("1，3-6,4", count: 6) == [0, 2, 3, 4, 5])
for bad in ["", "0", "3-2", "4", "2,,1", "-1", "1-", "2.5", "1,5000000000000"] {
  mustFail { try Paper.indices(bad, count: 3) }
}
let quote = try document.extract(.excerpt, pages: "3", excerpt: "only my text")
try check(quote.hasSuffix("only my text") && !quote.contains("p.3"))
mustFail { try document.extract(.excerpt, pages: "", excerpt: "") }
mustFail {
  try document.extract(.excerpt, pages: "", excerpt: String(repeating: "a", count: 90001))
}
print("PASS: PDFKit retrieval, excerpts, ranges and text limits")

var tracker = DownloadTracker(directory: dir)
let chrome: (URL) -> Bool = { $0.lastPathComponent != "other.pdf" }
try check(try tracker.scan(origin: chrome).isEmpty)
let good = dir.appendingPathComponent("new.PDF")
try fm.copyItem(at: sample, to: good)
try fm.copyItem(at: sample, to: dir.appendingPathComponent("other.pdf"))
try Data("plain text".utf8).write(to: dir.appendingPathComponent("wrong.pdf"))
try fm.createSymbolicLink(at: dir.appendingPathComponent("link.pdf"), withDestinationURL: sample)
try check(try tracker.scan(origin: chrome).isEmpty)
try check(try tracker.scan(origin: chrome).map(\.lastPathComponent) == ["new.PDF"])
for _ in 0..<14 { try check(try tracker.scan(origin: chrome).isEmpty) }
try check(!tracker.needsRetry)
print("PASS: ignore old files, symlinks, unrelated files and duplicate events")

let prompt = "Question\n" + String(repeating: "éΩ", count: 44000)
for provider in Provider.allCases {
  let model = provider.models.first ?? "Gemini Test"
  for effort in [""] + provider.efforts(for: model) {
    let (args, input) = try provider.request(model: model, effort: effort, prompt: prompt)
    try check(!args.contains(prompt))
    try check(args[args.firstIndex(of: "--model")! + 1] == model)
    if effort.isEmpty {
      try check(!args.contains("--effort"))
    } else {
      try check(args[args.firstIndex(of: "--effort")! + 1] == effort)
    }
    if provider == .agy {
      let object = try JSONSerialization.jsonObject(with: input) as! [String: Any]
      try check((object["message"] as! [String: String])["content"] == prompt)
    } else {
      try check(Data(prompt.utf8) == input)
    }
  }
  mustFail { try provider.request(model: "--shell", effort: "", prompt: "") }
  mustFail { try provider.request(model: "", effort: "bad", prompt: "") }
  let (defaultArgs, _) = try provider.request(model: "", effort: "", prompt: "")
  try check(!defaultArgs.contains("--model") && !defaultArgs.contains("--effort"))
  print("PASS: \(provider.rawValue) · \(model) · \(provider.efforts(for:model))")
}
try check(try Provider.agy.parse(#"{"event":"result","result":{"response":"Hello"}}"#) == "Hello")
mustFail { try Provider.agy.parse("invalid output") }
let out = try Provider.gpt.run(
  [], input: Data(prompt.utf8), override: URL(fileURLWithPath: "/bin/cat"))
try check(out == prompt)
mustFail { try Provider.gpt.run(["2"], timeout: 0.1, override: URL(fileURLWithPath: "/bin/sleep")) }
print("PASS: JSON answer, long Unicode prompts, timeout")

func menu(_ input: String) -> [CommandRow] {
  SlashMenu.rows(
    for: input, provider: .gpt, models: ["gpt-a", "gpt-b"], selected: "gpt-a",
    levels: ["low", "medium", "high", "xhigh", "max"], effort: "low")
}
try check(menu("What is this?").isEmpty)
try check(menu("/").map(\.label).prefix(3) == ["/model", "/effort", "/agent"])
try check(menu("/agent claude").first?.action == .provider(.claude))
try check(menu("/MODEL gpt-b").first?.action == .model("gpt-b"))
try check(menu("/model sample-v2").first?.action == .model("sample-v2"))
try check(menu("/effort bad").isEmpty)
try check(menu("/effort high").first?.action == .effort("high"))
try check(menu("/effort default").first?.action == .effort(""))
try check(menu("/pages 2-4").first?.action == .scope(.pages, "2-4"))
try check(menu("/quote this line").first?.action == .scope(.excerpt, "this line"))
try check(menu("/open ~/not-a-pdf.txt").isEmpty)
print("PASS: slash menu, service, custom model, effort and scope")

// All three CLI formats feed the same renderer. Keep the source for Copy and history.
let markdown = """
  ## Evidence
  **Strong** and *weak* in `score` [PDF p.3]
  \u{7D50}\u{679C} [paper](https://example.org/)

  - Result
    1. Nested

  > A quote

  ---

  | Name | Value | Unit |
  | :--- | ---: | :--- |
  | **Test** | | ms |

  ```swift
  print("**literal**")
  ```
  """
for provider in Provider.allCases {
  let wire =
    provider == .agy
    ? String(
      decoding: try JSONSerialization.data(withJSONObject: [
        "event": "result", "result": ["response": markdown],
      ]), as: UTF8.self) : markdown
  let turn = Turn(
    question: "Why?", answer: try provider.parse(wire), model: provider.rawValue, scope: "1-3")
  let blocks = ChatMarkdown(turn.answer).blocks
  try check(blocks.count == 8)
  guard case .text(let title, heading: 2) = blocks[0].content,
    case .text(let prose, heading: nil) = blocks[1].content,
    case .rule = blocks[5].content,
    case .table(let table) = blocks[6].content,
    case .code(let code, language: "swift") = blocks[7].content
  else { fatalError("Unexpected Markdown structure for \(provider.rawValue)") }
  try check(String(title.characters) == "Evidence")
  try check(
    String(prose.characters) == "Strong and weak in score [PDF p.3]\n\u{7D50}\u{679C} paper")
  try check(prose.runs.contains { $0.inlinePresentationIntent == .stronglyEmphasized })
  try check(prose.runs.contains { $0.inlinePresentationIntent == .emphasized })
  try check(prose.runs.contains { $0.inlinePresentationIntent == .code })
  try check(prose.runs.contains { $0.link?.absoluteString == "https://example.org/" })
  try check(blocks[2].marker == "•" && blocks[3].marker == "1." && blocks[3].depth == 2)
  try check(blocks[4].quoted)
  try check(
    table.rows.count == 2 && table.columns.count == 3 && table.columns[1].alignment == .right)
  try check(table.rows[1][1].characters.isEmpty && String(table.rows[1][2].characters) == "ms")
  try check(code == #"print("**literal**")"#)
  try check(
    turn.answer == markdown && questionPrompt("How?", text: "", history: [turn]).contains(markdown))
  print("PASS: \(provider.rawValue) Markdown, citations, nested lists, tables, code and history")
}
let plain = "A + B = C\n\nSecond line  [PDF p.4]"
guard case .text(let literal, heading: nil) = ChatMarkdown(plain).blocks.first?.content
else { fatalError("Expected plain text") }
try check(String(literal.characters) == plain)
let links = "[file](file:///tmp/example) [app](custom:foo) ![alt](https://example.org/image.png)"
guard case .text(let safe, _) = ChatMarkdown(links).blocks.first?.content
else { fatalError("Expected inert links") }
try check(safe.runs.allSatisfy { $0.link == nil && $0.imageURL == nil })
try check(String(safe.characters) == "file app alt")
print("PASS: plain text, local links and remote image handling")

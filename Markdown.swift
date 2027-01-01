import SwiftUI

// Keep the source in Turn for copying and follow-up questions. Only the view
// interprets Markdown, using Foundation's block and inline presentation intents.
struct ChatMarkdown {
  final class Table {
    let id: Int
    let columns: [PresentationIntent.TableColumn]
    private(set) var rows: [[AttributedString]] = []

    init(id: Int, columns: [PresentationIntent.TableColumn]) {
      self.id = id
      self.columns = columns
    }

    func add(_ text: AttributedString, at row: Int, column: Int) {
      while rows.count <= row {
        rows.append(Array(repeating: AttributedString(), count: columns.count))
      }
      rows[row][column] = text
    }
  }

  struct Block {
    enum Content {
      case text(AttributedString, heading: Int?)
      case code(String, language: String?)
      case table(Table)
      case rule
    }
    var content: Content
    var marker: String?
    var depth = 0
    var quoted = false
  }

  private(set) var blocks: [Block] = []

  init(_ source: String) {
    let literal = Block(content: .text(AttributedString(source), heading: nil))
    guard
      let parsed = try? AttributedString(
        markdown: source,
        options: .init(interpretedSyntax: .full, failurePolicy: .throwError))
    else {
      blocks = [literal]
      return
    }

    var lastItem: Int?
    var currentTable: Table?
    var formatted = false
    // Foundation concatenates paragraphs and table cells without delimiters.
    // Slice by intent identity so emphasis and links stay in their parent block.
    for (intent, range) in parsed.runs[\.presentationIntent] {
      let path = intent?.components ?? []
      let text = Self.inline(AttributedString(parsed[range]), formatted: &formatted)
      var block = Block(content: .text(text, heading: nil))
      if path.count >= 3, case .tableCell(let column) = path[0].kind,
        case .table(let columns) = path[2].kind, columns.indices.contains(column)
      {
        let row: Int
        if case .tableRow(let n) = path[1].kind { row = n } else { row = 0 }
        if let table = currentTable, table.id == path[2].identity {
          table.add(text, at: row, column: column)
          continue
        }
        let table = Table(id: path[2].identity, columns: columns)
        table.add(text, at: row, column: column)
        currentTable = table
        block.content = .table(table)
        formatted = true
      }
      var item: (id: Int, ordinal: Int)?
      var numbered = false
      for component in path {
        switch component.kind {
        case .header(let level):
          block.content = .text(text, heading: level)
        case .codeBlock(let language):
          var code = String(text.characters)
          if code.last == "\n" { code.removeLast() }
          block.content = .code(code, language: language)
        case .thematicBreak: block.content = .rule
        case .blockQuote: block.quoted = true
        case .listItem(let ordinal):
          if item == nil { item = (component.identity, ordinal) }
          block.depth += 1
        case .orderedList: if block.depth == 1 { numbered = true }
        default: continue
        }
        formatted = true
      }
      if let item, item.id != lastItem { block.marker = numbered ? "\(item.ordinal)." : "•" }
      lastItem = item?.id
      blocks.append(block)
    }
    if blocks.isEmpty || !formatted { blocks = [literal] }
  }

  static func webLink(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
      let host = url.host, !host.isEmpty
    else { return false }
    return true
  }

  private static func inline(_ value: AttributedString, formatted: inout Bool) -> AttributedString {
    var result = AttributedString()
    for run in value.runs {
      let style = run.inlinePresentationIntent ?? []
      if style.contains(.softBreak) || style.contains(.lineBreak) {
        result += AttributedString("\n")
        continue
      }
      var part = AttributedString(value[run.range])
      part.presentationIntent = nil
      // Never fetch embedded images or dispatch arbitrary app/file URLs.
      if run.imageURL != nil {
        part.imageURL = nil
        formatted = true
      }
      if let url = run.link {
        if !webLink(url) { part.link = nil }
        formatted = true
      }
      if !style.isEmpty { formatted = true }
      if style.contains(.code) {
        part.font = Font.system(.callout, design: .monospaced)
        part.backgroundColor = Color.secondary.opacity(0.13)
      }
      result += part
    }
    return result
  }
}

struct MarkdownMessage: View, Equatable {
  let source: String

  var body: some View {
    let blocks = ChatMarkdown(source).blocks
    VStack(alignment: .leading, spacing: 8) {
      ForEach(blocks.indices, id: \.self) { index in
        let block = blocks[index]
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          if block.depth > 0 {
            Text(verbatim: block.marker ?? "").monospacedDigit().foregroundStyle(.secondary)
              .frame(minWidth: 14, alignment: .trailing)
          }
          content(block.content)
        }
        .padding(.leading, CGFloat(min(6, max(0, block.depth - 1))) * 14)
        .padding(.leading, block.quoted ? 11 : 0)
        .overlay(alignment: .leading) {
          if block.quoted { Capsule().fill(.tint).frame(width: 3) }
        }
      }
    }
    .textSelection(.enabled)
    .environment(\.openURL, OpenURLAction { ChatMarkdown.webLink($0) ? .systemAction : .discarded })
  }

  // Let the parent chat handle scrolling unless this block needs more width.
  private func overflow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    let view = content()
    return ViewThatFits(in: .horizontal) {
      view.fixedSize(horizontal: true, vertical: false)
      ScrollView(.horizontal) { view }
    }
  }

  @ViewBuilder
  private func content(_ content: ChatMarkdown.Block.Content) -> some View {
    switch content {
    case .text(let value, let level):
      if let level {
        Text(value).font(level == 1 ? .title2 : level == 2 ? .title3 : .headline)
          .bold().accessibilityAddTraits(.isHeader).fixedSize(horizontal: false, vertical: true)
      } else {
        Text(value).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
      }
    case .rule: VStack { Divider() }
    case .code(let code, let language):
      VStack(alignment: .leading, spacing: 6) {
        if let language, !language.isEmpty {
          Text(verbatim: language).font(.caption).foregroundStyle(.secondary)
        }
        overflow {
          Text(verbatim: code).font(.system(.callout, design: .monospaced))
            .fixedSize().lineSpacing(3)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(10).background(
        Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
    case .table(let table):
      overflow {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
          ForEach(table.rows.indices, id: \.self) { r in
            GridRow(alignment: .top) {
              ForEach(table.columns.indices, id: \.self) { c in
                let column = table.columns[c].alignment
                let alignment: Alignment =
                  column == .right ? .trailing : column == .center ? .center : .leading
                Text(table.rows[r][c]).font(.callout).fontWeight(r == 0 ? .semibold : .regular)
                  .fixedSize(horizontal: false, vertical: true)
                  .frame(minWidth: 28, maxWidth: 170, alignment: alignment)
                  .padding(.horizontal, 8).padding(.vertical, 6)
                  .gridColumnAlignment(alignment.horizontal)
              }
            }
            .background(Color.secondary.opacity(r == 0 ? 0.13 : r.isMultiple(of: 2) ? 0.05 : 0))
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.2)))
      }
    }
  }
}

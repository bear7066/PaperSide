import SwiftUI
import UniformTypeIdentifiers

private let accent = Color(
  nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(red: 0.15, green: 0.67, blue: 0.60, alpha: 1)
      : NSColor(red: 0.02, green: 0.42, blue: 0.38, alpha: 1)
  })
private let panel = Color(nsColor: .controlBackgroundColor)

struct Sidebar: View {
  @ObservedObject var library: Library
  @FocusState private var typing: Bool
  @State private var copied: UUID?
  @State private var targeting = false

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      conversation
      Divider()
      controls
    }
    .frame(minWidth: 344, maxWidth: .infinity, minHeight: 520, maxHeight: .infinity)
    .background(Color(nsColor: .windowBackgroundColor))
    .tint(accent)
    .overlay(RoundedRectangle(cornerRadius: 15).stroke(targeting ? accent : .clear, lineWidth: 3))
    .onDrop(of: [.fileURL], isTargeted: $targeting) { items in
      guard let first = items.first else { return false }
      first.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
        if let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
          DispatchQueue.main.async { library.receive(url) }
        }
      }
      return true
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 11) {
      HStack(spacing: 8) {
        Image(systemName: "book.pages.fill").foregroundStyle(accent).font(.title2)
        Text("PaperSide").font(.system(size: 17, weight: .semibold, design: .rounded))
        Spacer()
        Button {
          library.choose()
        } label: {
          Label("Open", systemImage: "folder")
        }
        .keyboardShortcut("o").disabled(library.busy)
        Menu {
          if library.provider == .agy { Button("Refresh agy models") { library.loadAgyModels() } }
          Toggle("Open new Chrome PDFs automatically", isOn: $library.watching)
          Toggle(
            "Open at login", isOn: Binding(get: { library.launchAtLogin }, set: library.setLogin))
          if !library.recent.isEmpty {
            Divider()
            Section("Recent PDFs") {
              ForEach(library.recent, id: \.id) { paper in
                Button(paper.url.lastPathComponent) { library.select(paper) }.disabled(library.busy)
              }
            }
          }
          Divider()
          Button("Clear this conversation…") { library.confirmClear = true }.disabled(
            library.busy || library.turns.isEmpty)
          Button("Quit PaperSide") { NSApp.terminate(nil) }
        } label: {
          Image(systemName: "ellipsis.circle")
        }.menuStyle(.borderlessButton).fixedSize()
          .confirmationDialog(
            "Clear the \(library.provider.rawValue) chat for this PDF?",
            isPresented: $library.confirmClear
          ) {
            Button("Clear", role: .destructive) { library.clear() }
          }
      }
      if let paper = library.paper {
        HStack(spacing: 10) {
          Image(systemName: "doc.richtext").font(.title2).foregroundStyle(accent)
          VStack(alignment: .leading, spacing: 3) {
            Text(paper.url.lastPathComponent).fontWeight(.medium).lineLimit(1)
              .truncationMode(.middle).help(paper.url.path)
            Text(
              "\(paper.pageCount) \(paper.pageCount == 1 ? "page" : "pages") · Annotate in Preview"
            ).font(.caption).foregroundStyle(.secondary)
          }
          Spacer(minLength: 0)
          Button {
            library.preview(paper)
          } label: {
            Image(systemName: "arrow.up.forward.square")
          }
          .buttonStyle(.plain).help("Open in Preview")
        }.padding(11).background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
      }
      if library.folderProblem {
        Text("Allow Downloads access for automatic opening or choose a PDF manually.").font(
          .callout
        ).foregroundStyle(.orange)
        Button("Reconnect Downloads") { library.configureWatcher() }
      } else if !library.watching {
        Button("Resume automatic opening") { library.watching = true }.buttonStyle(.link)
      }
      if let next = library.incoming {
        Button("Switch to \(next.url.lastPathComponent)") { library.select(next) }
          .buttonStyle(.link).lineLimit(1).disabled(library.busy)
      }
    }.padding(.horizontal, 16).padding(.vertical, 13)
  }

  private var conversation: some View {
    ScrollViewReader { reader in
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if library.turns.isEmpty && !library.busy && !library.draft.hasPrefix("/") {
            VStack(spacing: 13) {
              Image(systemName: library.paper == nil ? "arrow.down.doc" : "text.bubble")
                .font(.system(size: 28, weight: .light)).foregroundStyle(accent)
                .padding(15).background(accent.opacity(0.09), in: Circle())
              Text(library.paper == nil ? "Download or drop a PDF" : "What would you like to know?")
                .font(.headline)
              Text(
                library.paper == nil
                  ? "Annotate in Preview. Ask questions here."
                  : "Type / to change model, effort or pages."
              )
              .font(.callout).foregroundStyle(.secondary)
            }.padding(.top, 28).frame(maxWidth: .infinity)
          }
          ForEach(library.turns) { turn in
            VStack(alignment: .leading, spacing: 10) {
              Text(turn.question).padding(11).background(
                accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 10)
              )
              .frame(maxWidth: .infinity, alignment: .trailing).textSelection(.enabled)
              HStack {
                Text(turn.model + " · " + turn.scope).font(.caption).fontWeight(.medium)
                  .foregroundStyle(.secondary)
                Spacer()
                Button {
                  NSPasteboard.general.clearContents()
                  NSPasteboard.general.setString(turn.answer, forType: .string)
                  copied = turn.id
                } label: {
                  Image(systemName: copied == turn.id ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.plain).help("Copy answer")
              }
              Text(verbatim: turn.answer).textSelection(.enabled).lineSpacing(4).fixedSize(
                horizontal: false, vertical: true)
            }.id(turn.id)
          }
          if library.busy {
            Text(library.draft).lineLimit(3).foregroundStyle(.secondary)
            HStack {
              ProgressView().controlSize(.small)
              Text("\(library.provider.rawValue) is reading…")
            }.id("working")
          }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
      }.background(panel)
        .onChange(of: library.busy) { _, busy in
          if busy { reader.scrollTo("working", anchor: .bottom) }
        }
        .onChange(of: library.turns.last?.id) { _, id in
          if let id { reader.scrollTo(id, anchor: .top) }
        }
    }
  }

  private var palette: some View {
    let items = library.commandRows
    return VStack(alignment: .leading, spacing: 4) {
      if items.isEmpty {
        Text("No matching commands or options").foregroundStyle(.secondary).padding(10)
      } else {
        ScrollViewReader { scroller in
          ScrollView {
            VStack(spacing: 1) {
              ForEach(Array(items.enumerated()), id: \.offset) { index, row in
                Button {
                  library.applyCommand(index)
                } label: {
                  HStack {
                    Text(row.label).font(.system(.body, design: .monospaced))
                      .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text(row.detail).font(.caption).foregroundStyle(.secondary)
                      .lineLimit(1).fixedSize()
                  }.padding(.horizontal, 9).frame(height: 30)
                    .background(
                      library.cursor == index ? accent.opacity(0.18) : .clear,
                      in: RoundedRectangle(cornerRadius: 7)
                    )
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).id(index)
              }
            }
          }.frame(height: min(CGFloat(items.count) * 31, 192))
            .onChange(of: library.cursor) { _, i in scroller.scrollTo(i) }
            .onChange(of: library.draft) { _, _ in scroller.scrollTo(0, anchor: .top) }
        }
      }
      HStack {
        Text("↑ ↓  Navigate    ↩  Choose    esc  Back")
        Spacer()
        Button("Cancel") { library.dismissCommand() }.buttonStyle(.plain)
      }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 3)
    }.padding(5).background(panel, in: RoundedRectangle(cornerRadius: 11))
  }

  private var controls: some View {
    let isCommand = library.draft.hasPrefix("/")
    let range =
      library.scope == .pages && !library.pages.isEmpty
      ? "p." + library.pages : library.scope.rawValue
    let model = library.model.isEmpty ? "Default" : library.model
    return VStack(alignment: .leading, spacing: 9) {
      if !library.message.isEmpty && !isCommand {
        Text(library.message).font(.callout).foregroundStyle(.orange).fixedSize(
          horizontal: false, vertical: true
        )
        .textSelection(.enabled)
      }
      if isCommand {
        palette
      } else if library.scope == .pages {
        TextField("PDF pages, e.g. 1,3-5", text: $library.pages).textFieldStyle(.roundedBorder)
          .disabled(library.busy)
      } else if library.scope == .excerpt {
        TextField("Paste an excerpt from the PDF", text: $library.excerpt, axis: .vertical)
          .lineLimit(2...4).textFieldStyle(.roundedBorder).disabled(library.busy)
      }
      HStack(alignment: .bottom, spacing: 8) {
        TextField("Ask about this paper or type /", text: $library.draft, axis: .vertical)
          .focused($typing).lineLimit(2...5).textFieldStyle(.plain)
          .font(.system(size: 14)).disabled(library.busy)
          .onChange(of: typing, initial: true) { _, value in library.promptActive = value }
          .onChange(of: library.focusRequest) { _, _ in typing = true }
        if library.busy {
          Button {
            library.cancel()
          } label: {
            Image(systemName: "stop.fill")
          }
          .buttonStyle(.borderedProminent).buttonBorderShape(.circle).help("Stop")
        } else {
          Button {
            library.ask()
          } label: {
            Image(systemName: isCommand ? "return" : "arrow.up").fontWeight(.bold)
          }
          .buttonStyle(.borderedProminent).buttonBorderShape(.circle)
          .keyboardShortcut(.return, modifiers: .command).help(
            isCommand ? "Apply command" : "Send ⌘↩"
          )
          .disabled(
            isCommand
              ? library.commandRows.isEmpty
              : (library.paper == nil
                || library.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        }
      }.padding(12).background(panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
          RoundedRectangle(cornerRadius: 12).stroke(
            typing ? accent.opacity(0.65) : Color.secondary.opacity(0.22)))
      HStack(spacing: 5) {
        Button("/") { library.beginCommand() }.font(.system(.caption, design: .monospaced).bold())
          .foregroundStyle(accent)
        Button(library.provider.rawValue) { library.beginCommand("/agent ") }.help("/agent")
        Text("·")
        Button(library.agyLoading && library.provider == .agy ? "Loading…" : model) {
          library.beginCommand("/model ")
        }
        .help("/model").truncationMode(.middle).layoutPriority(-1)
        Text("·")
        Button(library.effort.isEmpty ? "Auto effort" : library.effort) {
          library.beginCommand("/effort ")
        }.help("/effort")
        Text("·")
        Button(range) { library.beginCommand() }.help("/pages、/quote、/full")
        Spacer(minLength: 0)
        Text("⌘↩")
      }.buttonStyle(.plain).font(.caption).lineLimit(1).foregroundStyle(.secondary).disabled(
        library.busy
      )
      .accessibilityHint(
        "Includes the last three turns for this scope and agent. Excerpts exclude history.")
    }.padding(.horizontal, 14).padding(.vertical, 12)
      .onChange(of: library.provider, initial: true) { _, value in
        if value == .agy && library.modelList[.agy]?.isEmpty != false { library.loadAgyModels() }
      }
  }
}

# PaperSide

A small macOS companion for reading research papers in **Preview**. Download a PDF in Chrome and PaperSide opens it in Preview, ready for highlights and text notes. Ask questions in the companion window using **Codex**, **Claude Code** or **Antigravity CLI**.

Type `/` to change the agent, model, reasoning effort or page range. Opening a PDF does not send its contents to an AI service.

## 1. Build and launch

You need macOS 14 or later and a recent version of Apple's Command Line Tools. The app uses SwiftUI, AppKit and PDFKit. There are no third-party Swift packages.

If `xcode-select -p` fails, run `xcode-select --install` and finish the installer first. Then run these commands in Terminal.

```sh
git clone https://github.com/bear7066/PaperSide.git
cd PaperSide
make
open PaperSide.app
```

The first build may take a few minutes. The Makefile signs the app locally. You can move the built app to Applications before first launch. To keep it running across restarts, choose **… → Open at login**. Closing the window leaves the menu bar icon active. Press **⌘Q** to quit.

## 2. Set up one or more agents

Install and sign in to at least one CLI for Q&A. You can read and annotate PDFs without an AI account.

| PaperSide agent | Install the CLI | Sign in from Terminal |
| --- | --- | --- |
| GPT | [OpenAI Codex](https://developers.openai.com/codex/cli/) | `codex login` |
| Claude | [Claude Code](https://code.claude.com/docs/en/quickstart) | `claude auth login` |
| agy | [Google Antigravity CLI](https://antigravity.google/docs/cli/) | `agy login` |

PaperSide uses each CLI's own authentication. Provider fees, quotas and model access still apply. Check that your chosen command works in Terminal. PaperSide looks in `~/.local/bin`, standard Homebrew paths, NVM's Node version directories and system paths.

## 3. Open a paper

**Try it first.** Drag an existing PDF into PaperSide or press **⌘O**. The filename appears above the chat and the PDF opens in Preview. To add a highlight, select text in Preview and click **Highlight**. For a text box, choose **Show Markup Toolbar → Text**, then drag the box into place. Press **⌘S** to save immediately. Preview handles PDF edits and autosave.

**For automatic opening from Chrome**, configure these settings once.

1. Visit `chrome://settings/content/pdfDocuments` and select **Download PDFs**.
2. Visit `chrome://settings/downloads`. Set the download location to `~/Downloads` and turn off **Ask where to save each file before downloading** if you want downloads to start without a prompt. That prompt setting affects all file types.
3. Keep PaperSide running and grant access to Downloads when macOS asks. Check **… → Open new Chrome PDFs automatically**.
4. Click a direct PDF link, for example [W3C's one-page test file](https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf). Both windows should show the same file.

This applies to **all new Chrome PDF downloads** in that folder. PaperSide checks for a Chrome download marker, a stable file size and a PDF header. It skips existing files at startup. Chrome may create numbered copies when you download a paper again. To keep working on an annotated copy, reopen that copy with **⌘O**.

## 4. Ask a question

Type `/`, move with **↑** and **↓**, and press **Return** to apply a command. **Esc** cancels the menu. Click the status line to change settings without losing the question you are typing. Press **⌘Return** or click the arrow to send a question.

For example, enter each command on its own, pressing Return after each one.

```text
/agent claude
/model sonnet
/effort medium
/pages 2-5
```

Then ask *Which experiment isolates the contribution of the proposed method? Cite the PDF page.* Press **⌘Return**. Check the page references against the paper. When multiple PDFs are open, check the filename in PaperSide before sending. Switching Preview tabs alone does not change the active paper in PaperSide.

Chat renders Markdown automatically for GPT, Claude and agy. Questions and answers can include headings, bold and italic text, links, nested lists, quotes, tables and code blocks. Scroll sideways inside wide tables or long code lines. Click the copy icon beside an answer to copy its original Markdown. Only HTTP and HTTPS links are clickable. Images show their alt text without downloading the image.

| Command | What it does |
| --- | --- |
| `/agent` | Choose GPT, Claude or agy. Shortcuts include `/gpt`, `/claude` and `/agy`. |
| `/model` | Choose a model or type a custom ID. Use `/model default` to let the CLI decide. |
| `/effort` | Set reasoning effort for the selected model, for example `/effort high`. Use `/effort default` to omit the flag. |
| `/pages 1,3-5` | Send text from those PDF pages. Page 1 is the first physical page. |
| `/quote` | Paste an excerpt and send only that excerpt and your question. |
| `/full` | Return to full-document text, the initial scope. |
| `/open` | Pick a PDF. You can also enter a path such as `/open ~/Downloads/paper.pdf`. |
| `/summary`, `/evidence`, `/limits` | Fill in an editable question for review before sending. |
| `/clear` | Clear the current paper's chat for the selected agent after confirmation. |

PaperSide remembers the model per agent and effort per model. Available levels depend on the CLI, model and account. GPT choices come from the local Codex cache. Claude offers common aliases. For agy, use **… → Refresh agy models** to reload the list.

## Privacy and limits

- PaperSide extracts text locally. Sending a question passes the selected text and the question to the chosen CLI. The CLI can send them to its service. Send only material you are allowed to share.
- Full-text and page-range questions include up to three recent exchanges for the same paper, agent and scope. Switching models within one agent can reuse that context. Excerpt mode sends no chat history.
- PaperSide keeps chat in memory until quit. Each CLI or provider may maintain separate logs and retention policies. Clearing a PaperSide chat only clears that local view.
- PaperSide requests restricted CLI modes and treats the PDF as untrusted input. These settings are not a security boundary. Review provider configuration before processing confidential documents.
- The app sends extracted text, without rendered figures, OCR or separate Preview annotations. Use `/quote` for a transcription. The limit is 90,000 characters of document text including page labels and 8,000 characters per question. Oversized selections prompt you to narrow the scope.
- If a download does not open, check Downloads permission and the destination folder. Use **⌘O** for other browsers, files without Chrome metadata, encrypted PDFs after unlocking, or files downloaded while PaperSide was closed.
- To undo the automation, disable **Open new Chrome PDFs automatically** and switch Chrome back to **Open PDFs in Chrome**. Restore the download prompt if you changed it.

## Development

```sh
make test    # Generate a temporary PDF and run local checks without model calls
make run     # Build and launch the app
make clean   # Remove local build products
```

The checks cover text extraction, page ranges, filtering downloads, prompt transport, timeouts, slash commands, model/effort arguments and Markdown replies from all three CLI formats. The app was built on Apple silicon with Swift 6.3 in Swift 5 language mode. Older CLI versions may lack required flags.

## License

[MIT](LICENSE)

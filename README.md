# Harness Bridge

**Use Codex, Claude Code, and Gemini in one Windows desktop chat.** Send a question to one agent or several, watch their replies arrive in the same room, and let them review each other's work in a shared project folder.

Harness Bridge launches the official clients on demand and uses your existing sign-ins and account quotas. You can keep Codex Desktop, Claude Code terminals, and the Antigravity App closed. No model API keys are required.

## Live demo

One message asks for a name and tagline for an accessible UI library. Codex, Claude Code, and Gemini each reply in the same room, using signed-in accounts without API keys.

![Live Harness Bridge recording showing one English prompt and separate replies from Claude Code, Codex, and Gemini in the same room](docs/harness-bridge-demo.gif)

## What you can do

- **Run a shared room.** Choose who answers each message and select the model and reasoning effort available to each agent. Enable a reply round when you want the agents to comment on one another's answers.
- **Work in a local folder.** Codex and Claude Code can use their native tools and surface permission requests. Gemini can read project files through Antigravity CLI in this version. Gemini calls use your Google account with credit overages disabled.
- **Reopen native conversations.** Browse recent local Codex and Claude Code sessions, read their history, and continue the same session from the Bridge. Open histories sync automatically.
- **Stay organized.** Bridge rooms, Codex sessions, and Claude Code sessions have separate sidebar groups. Search by title or folder, right-click to pin a conversation, and look for the yellow unread dot. It turns blue after the history loads.

## Quick start on Windows

The app's current interface is in Portuguese. The steps below include the button labels you will see.

1. Install [Node.js](https://nodejs.org/) 22.12 or later.
2. Install and sign in to the clients you want to use. Check that their commands are available on your PATH.

   | Agent | Official client | Windows command |
   | --- | --- | --- |
   | Codex | [Codex CLI](https://developers.openai.com/codex/cli) | `codex.cmd` |
   | Claude Code | [Claude Code native installer](https://code.claude.com/docs/en/setup) | `claude.exe` |
   | Gemini | [Antigravity CLI](https://antigravity.google/docs/cli/install/) with Google sign-in | `agy.exe` |

3. Clone the repository and install its dependencies.

   ```powershell
   git clone https://github.com/gupolicarpo/harness-bridge.git
   cd harness-bridge
   npm ci --ignore-scripts
   ```

4. Open **Abrir Harness Bridge.cmd**. The first launch builds the launcher with the Windows .NET Framework 4.x compiler. After that you can open **app/Harness Bridge.exe** directly.
5. In **Sessões** (Sessions), choose **+ Sessão** to create a room. Mark the agents you want, pick their models, and press **Ctrl+Enter** to send. To work in a project folder, choose **Abrir pasta** (Open folder) and enable **Trabalhar na pasta** (Work in folder).

## How it works

The Bridge coordinates the discussion and saves room history locally. Each official client handles authentication, model execution, and its own session. The clients run on your computer and communicate with their providers for inference. With replies enabled (**Incluir réplicas**), the Bridge sends one additional turn to each selected agent after the first responses arrive.

In the sidebar, **Codex** and **Claude Code** each show up to 100 recent native sessions. Opening a session shows up to 160 recent text messages. A new message sent from that view goes to the existing native session. Gemini currently joins Bridge rooms through Antigravity CLI.

Room history, preferences, and prepared attachments live under `%LOCALAPPDATA%\HarnessBridge`. If you want shared tasks and project status, open **Recursos do projeto** (Project resources), select a Git repository, and click **Preparar pasta** (Prepare folder). This feature uses [Concord MCP](https://github.com/Get-Concord-AI/concord-mcp).

## Voice and attachments

**Ler respostas** (Read replies) uses Windows text-to-speech. For microphone transcription and attachment processing, install Python 3.13, put `python.exe` on your PATH, and run these commands from the repository root.

```powershell
python -m pip install -r requirements-media.txt
python -c "from faster_whisper import WhisperModel; WhisperModel('base', device='cpu', compute_type='int8')"
```

The second command downloads the speech model once. Microphone transcription runs locally after that.

## License

Harness Bridge is available under the [MIT License](LICENSE). Concord MCP is an independent project by Concord AI and is also MIT-licensed. See [LICENSE-CONCORD](LICENSE-CONCORD) and the font notices in [app/Fonts](app/Fonts).

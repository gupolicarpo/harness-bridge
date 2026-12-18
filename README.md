# Harness Bridge

**Use Codex, Claude Code, Gemini, Qwen Code, and DeepSeek in one Windows desktop chat.** Send a question to one agent or several, watch their replies arrive in the same room, and let them review each other's work in a shared project folder.

Harness Bridge launches the official clients on demand and uses their configured authentication. Codex, Claude Code, Gemini, and DeepSeek use your account sign-ins. Qwen Code also supports QwenCloud credits with a key configured inside Qwen Code.

## Live demo

One message asks for a name and tagline for an accessible UI library. Codex, Claude Code, and Gemini each reply in the same room, using signed-in accounts without API keys.

![Live Harness Bridge recording showing one English prompt and separate replies from Claude Code, Codex, and Gemini in the same room](docs/harness-bridge-demo.gif)

## What you can do

- **Run a shared room.** Choose who answers, their models and reasoning effort, and how many follow-up rounds they use to respond to one another.
- **Delegate from a room.** Have a lead from any of the five harnesses assign a task to a model in a child conversation and use the result in its reply.
- **Run an approved workflow.** Generate a plan, assign individual subtasks, and approve them before the agents edit project files.
- **Work in a local folder.** Codex and Claude Code can use their native tools and surface permission requests. Gemini can read project files through Antigravity CLI in this version. Gemini calls use your Google account with credit overages disabled.
- **Reopen native conversations.** Browse recent local Codex and Claude Code sessions, read their history, and continue the same session from the Bridge. Open histories sync automatically.
- **Stay organized.** Bridge rooms, Codex sessions, and Claude Code sessions have separate sidebar groups. Search by title or folder, right-click to pin a conversation, and look for the yellow unread dot. It turns blue after the history loads.

## Quick start on Windows

Download the Windows x64 preview installer from [GitHub Releases](https://github.com/gupolicarpo/harness-bridge/releases). It includes Node.js and the Bridge's dependencies and adds **Harness Bridge** to the Start menu. Install and sign in to each harness you want to use. The installer uses a per-user folder and leaves your local Bridge data in place when you uninstall.

### Optional Claude Code history

The Bridge uses the official Claude Code client for conversations. New Windows installers leave the separate Claude Agent SDK out of the setup. Add it only if you want to open and continue existing Claude Code sessions in the Bridge sidebar.

With [Node.js and npm](https://nodejs.org/en/download) available, run this once for your Windows user, then select **Refresh sessions** under **Claude Code** in the sidebar.

```powershell
npm.cmd install --prefix "$env:LOCALAPPDATA\HarnessBridge\optional\claude-history" --ignore-scripts @anthropic-ai/claude-agent-sdk@0.3.348
```

### Build the Windows installer

With the official x64 Node.js distribution and [Inno Setup](https://jrsoftware.org/isinfo.php), run the installer builder from the repository root. It takes its app files from the requested Git revision and writes the installer and its SHA-256 checksum to the output folder.

```powershell
./scripts/Build-WindowsInstaller.ps1 -CompilerPath "<path to ISCC.exe>" -OutputDirectory "$env:TEMP\hb" -Revision HEAD -Version "0.1.0-preview.2"
```

If you prefer to run from a source checkout, follow the steps below.

Harness Bridge is available in English and Brazilian Portuguese. Use **English / Português** at the bottom of the sidebar to switch. On first launch the app follows your Windows display language if it is Portuguese and uses English otherwise. The app remembers your choice.

1. Install [Node.js](https://nodejs.org/) 22.12 or later.
2. Install and sign in to the clients you want to use. Check that their commands are available on your PATH.

   | Agent | Official client | Windows command |
   | --- | --- | --- |
   | Codex | [Codex CLI](https://developers.openai.com/codex/cli) | `codex.cmd` |
   | Claude Code | [Claude Code native installer](https://code.claude.com/docs/en/setup) | `claude.exe` |
   | Gemini | [Antigravity CLI](https://antigravity.google/docs/cli/install/) with Google sign-in | `agy.exe` |
   | Qwen | [Qwen Code Desktop](https://github.com/QwenLM/qwen-code/releases) | Bundled Qwen Code runtime |
   | DeepSeek | [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) | Sign in to DeepSeek in its web interface once |

3. Clone the repository and install its dependencies.

   ```powershell
   git clone https://github.com/gupolicarpo/harness-bridge.git
   cd harness-bridge
   npm ci --ignore-scripts
   ```

4. Open **Abrir Harness Bridge.cmd**. The first launch builds the launcher with the Windows .NET Framework 4.x compiler. After that you can open **app/Harness Bridge.exe** directly.
5. In **Sessions** (**Sessões**), choose **+ Session** (**+ Sessão**) to create a room. Open **Participants** (**Participantes**) in the room header, choose the agents and models, and press **Ctrl+Enter** to send. To work on project files, choose **Open folder** (**Abrir pasta**) and enable **Work in folder** (**Trabalhar na pasta**) under **Sources and context**.

For QwenCloud Token Plan credits, set up **QwenCloud → Token Plan → Singapore** in Qwen Code using the plan-specific key. Select **Default** (**Padrão**) in the Bridge to use the model already configured in Qwen Code. The Bridge launches the bundled runtime and passes the conversation through it. Qwen can answer in the room and review project files in plan mode. [Official Qwen Code setup](https://docs.qwencloud.com/developer-guides/clients-and-developer-tools/qwen-code)

Qwen Code manages its own memory. When auto-memory is enabled, Qwen Code may make additional model calls to save or consolidate memories. [Qwen Code memory settings](https://qwenlm.github.io/qwen-code-docs/en/users/features/memory/#turning-it-on-or-off)

Enable **DeepSeek** in the room and choose **V4 Pro** or **V4.1 Flash** and a reasoning effort. These are models exposed by the DeepSeek Account provider in the tested installation. After you sign in through `dsh web`, the Bridge starts the installed harness over its ACP connection when you send a message. The browser can be closed. The integration uses your DeepSeek account and its quota. In project mode DeepSeek can inspect the selected folder with read-only permissions. [DeepSeek ACP](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/acp/acp/README.md)

## How it works

The Bridge coordinates the discussion and saves room history locally. Each official client handles authentication, model execution, and its own session. The clients run on your computer and communicate with their providers for inference.

### Follow-up rounds

Select at least two participants. In **Sources and context**, set **Follow-up rounds** from **0** to **5**. With **0**, everyone answers once. Each additional round waits for the previous responses, then gives every participant a turn to build on them. Two participants and two follow-up rounds can produce up to six model calls. The composer shows the maximum before you send.

### Delegate to child conversations

Claude Code, Codex, Gemini through Antigravity CLI, Qwen Code, and DeepSeek Harness can each lead or receive delegated work.

1. In **Participants**, select one lead. Turn on **Allow delegation** in **Sources and context**.
2. In **Participants**, set the models and any available reasoning effort for the delegates. Ask the lead to pass a specific task to a harness.
3. Review the proposed task, model, and access in the approval card. After approval, open the child conversation from the sidebar or the link in the parent timeline.

The child saves its own history. Its result appears in the parent timeline and goes back to the lead for its reply. **Stop delegation** cancels active child calls. Delegates use the configured sign-in or provider for their harness. In an isolated room, Qwen Code can still use the Token Plan profile saved in Qwen Code. A delegated edit requires the lead to have edit access and the target harness to support edits in the room.

In the sidebar, **Codex** and **Claude Code** each show up to 100 recent native sessions. Opening a session shows up to 160 recent text messages. A new message sent from that view goes to the existing native session. Gemini currently joins Bridge rooms through Antigravity CLI.

Room history, preferences, and prepared attachments live under `%LOCALAPPDATA%\HarnessBridge`. If you want shared tasks and project status, open **Project resources** (**Recursos do projeto**), select a Git repository, and click **Set up folder** (**Preparar pasta**). This feature uses [Concord MCP](https://github.com/Get-Concord-AI/concord-mcp).

## Slash commands in Bridge Rooms

Type `/` at the start of the message box to open the menu. Keep typing to filter. Select a suggestion to fill the message box. Press Enter to send, Tab to complete a highlighted suggestion, or Esc to dismiss the list. Use Shift+Enter for a new line. The menu works with project workflows on or off.

Room actions such as `/model`, `/effort`, `/new`, `/clear`, `/rename`, `/resume`, `/copy`, `/diff`, `/mcp`, `/skills`, and `/permissions` work with any selection. `/email` and `/web` open the Bridge's specialist features.

| Command | Selection required | Action in the Bridge |
| --- | --- | --- |
| `/compact` | At least one of Claude Code, Codex, or Gemini | Compact each supported participant’s saved context for the next turn and keep the visible transcript. Qwen and DeepSeek are skipped. |
| `/context` | Claude Code, Gemini, or both | Open Sources and context for the current room. |
| `/status` | Claude Code, Codex, or both | Show the room's active participants, models, effort, and settings. |
| `/doctor` | Claude Code only | Run Bridge connection diagnostics. |
| `/mention` | Codex only | Open the file picker to attach context. |
| `/projects` | Gemini only | Choose a project folder in the Bridge. |

In longer Bridge Rooms, Claude Code, Codex, Qwen Code, and DeepSeek Harness can use the built-in `search_history` tool to look up older messages from that room. Gemini can also use it when the room already supplies a shared MCP to Antigravity. DeepSeek uses the HTTP MCP capability advertised by the installed ACP client and keeps the normal inline context with older clients. Search runs locally, returns short excerpts, and covers the room's ordinary chat messages. Room search stays inside the room and excludes attachment data and specialist results. In original Claude Code and Codex sessions, the tool uses the messages loaded from that session. In workflows, it uses only the history selected for that run, and the active task and approved work remain in the prompt. The harness still processes any excerpt it retrieves as part of the current turn.

With multiple participants, the menu shows a harness-dependent command only when every selected participant supports it through the Bridge, except for /compact, which can run on the supported participants in a mixed room. The reference catalogs also include terminal interfaces, account settings, and commands supplied by plugins and skills. To make one of those actions available here, the Bridge needs an equivalent room action or an integration that can call the harness command directly. [Claude Code commands](https://code.claude.com/docs/en/commands) · [Codex developer commands](https://learn.chatgpt.com/docs/developer-commands?surface=cli) · [Antigravity CLI commands](https://antigravity.google/docs/cli/reference/)

The line below the composer shows the latest token reading for each active context. When the harness provides the window size, it shows used, maximum, and remaining tokens. Harnesses that only report turn usage are labeled accordingly. A compacted context gets a new reading after the next reply.

## Slash commands in individual sessions

Open a native conversation under **Codex** or **Claude Code** in the sidebar and type `/`. Select a suggestion to fill the box, then press Enter to run it. `/compact` compacts the original session using its harness. Claude Code also accepts `/compact <instructions>`. The menu includes `/rename [name]`, `/copy [N]`, `/diff`, `/resume`, and `/refresh`. Codex also offers `/status` for the conversation’s title, folder, and ID.

Choose **Native terminal** (or send `/terminal`) to open the official CLI in a Bridge window. The CLI resumes the selected session in its original folder with the same signed-in account. Type `/` there for the commands available in your installed version, including interactive menus and installed extensions. If you enter an unrecognized slash command in the Bridge composer, the Bridge opens the terminal so you can run it there yourself. Close the terminal to return to the session and refresh its history.

On Windows the terminal uses the WebView2 Runtime and a local WebView2 SDK (version compatible with .NET Framework). If the SDK is absent from your NuGet cache, install it once from the repository root:

```powershell
$package = Join-Path $PWD 'node_modules/.bridge-webview2.zip'
Invoke-WebRequest -UseBasicParsing 'https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.3124.44/microsoft.web.webview2.1.0.3124.44.nupkg' -OutFile $package
Expand-Archive -LiteralPath $package -DestinationPath 'node_modules/.bridge-webview2' -Force
Remove-Item -LiteralPath $package
```

For Codex Desktop actions, `/desktop` opens the selected local conversation in the installed app using its official thread link. Desktop commands such as `/pet` and `/usage` can also open that conversation from the Bridge menu. Run the command in the Codex Desktop composer. Its documented thread link opens an existing conversation and does not execute commands in it.

To check the Bridge's command menu and routing without contacting models or connected services, run `powershell -NoProfile -File scripts/Test-BridgeSlashCommands.ps1`. The script uses a temporary Windows interface and does not execute commands in the original clients.

## Isolated Git checkouts and approvals

With **Work in folder** on, enable **Git checkout per agent** under **Sources and context**. Bridge reuses a separate branch and checkout per participant in the room. All copies start from the same commit, captured when the first copy is created. Uncommitted changes stay in the original directory. Select an agent under **View changes** to see edits against the starting commit, including commits made in that copy. Copies stay on disk and changes are integrated manually.

Native tool requests from Claude Code and Codex appear as inline approval cards, both in Bridge Rooms and when continuing an original session. Each card names the requester, displays the action and payload, and offers a one-time approval or denial.

## Project workflows

Open **Workflows** (**Fluxos**) in a project and turn on **Enable workflows for this project**. New projects start with workflows off. The switch is saved for each project. Turning it off hides the room shortcut and blocks planning and approval while keeping pending plans and run history available.

1. Choose a harness, model, and supported effort for each stage of **Plan → Implement → Review**. The Implement selection supplies the initial assignee for each suggested subtask.
2. Enter a task and click **Generate plan**. From a Bridge Room, you can also choose **Run as workflow** and select the room messages to include.
3. Review the AI's suggestions. Add, edit, or remove subtasks and choose a harness, model, and effort for each. Use **Save plan** to return to a pending plan later.
4. Click **Approve plan and implement** to start work on the project files. The Bridge runs approved subtasks in order and passes their reports to the reviewer.

Planning and review can use Claude Code, Codex, or Gemini through Antigravity and access the project in read-only mode. Implementation subtasks use Claude Code or Codex with permission to edit the project folder. Every run has its own local history with its plan, assignments, and results. Model calls use the selected clients' existing accounts and quotas.

## Specialist conversations

Every specialist under **Agents** has its own conversation, local history, and draft. For new specialists, use `Register-BridgeAgent` with a stable ID to create the sidebar entry and session, and use `Add-BridgeAgentMessage` with that ID to record requests and replies.

In the Email agent, use `/compose <instructions>` with Claude Code or Codex to draft a message in that conversation. Choose the model and effort there. The drafting harness receives only those instructions. Mailbox searches and actions still run through the configured mail connector. Model preferences are saved separately for each specialist.

### Web Research

Expand **Agents → Web Research** and choose **New search**. A `/web <question>` typed in a Bridge room also switches to the specialist. Choose the harness, model, and supported effort level inside Web Research. The Bridge uses your signed-in Claude Code, Codex, or Gemini (Antigravity) account with native public web tools. Questions and results stay in the local Web Research conversation.

## Gmail and Outlook in the room

The Bridge can search multiple Gmail mailboxes through Composio Connect and one Outlook mailbox. Expand **Agents** in the left sidebar, just after **Claude Code**, then expand **Email**. Choose **Email accounts** to connect each account in your browser. Choose **Search email** to start a search, or send `/email invoice` to search by subject across connected mailboxes. Results show the mailbox, date, sender and subject, with up to eight matches per account. Search results stay in the local history of the view where you requested them. Mail results are excluded from the room's automatic model context. [Gmail message search](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.messages/list) · [Microsoft Graph message search](https://learn.microsoft.com/en-us/graph/search-query-parameter)

### Through Composio

Select **Email → Connect Gmail through Composio** or **Connect Outlook through Composio**, then sign in in your browser. This connects through the Composio MCP without entering an API key. Gmail subject searches use each active private Gmail connection under the same Composio profile and deduplicate by mailbox address. The results are grouped by mailbox. To add another Gmail, choose **Add Gmail accounts in Composio** in **Email accounts**, then open **For You → Connect Apps** and authorize the additional Google account. The next search picks it up.

Outlook and Gmail write actions use the configured provider connection. If its default changes, reconnect it in the Bridge. The room supports these commands for those connections:

| Room command | Action |
| --- | --- |
| `/email invoice` | Search both connected mailboxes by subject |
| `/email draft gmail person@example.com \| Subject \| Message` | Save an unsent draft |
| `/email send outlook person@example.com \| Subject \| Message` | Send an email after confirmation |
| `/email trash gmail MESSAGE_ID` | Move the matching message to Trash after confirmation |
| `/email folders outlook` | List folder names and IDs |
| `/email delete-folder outlook FOLDER_ID` | Move an Outlook folder to Deleted Items after confirmation |
| `/email delete-folder gmail LABEL_ID` | Remove a Gmail user label after confirmation |

Use the message ID from search or the folder ID from the folder list. A client with the local Bridge MCP can submit these same commands using `bridge_send` while the room is idle.

### Composio project key (read-only)

Select **Connect Gmail through a Composio project key** or **Connect Outlook through a Composio project key** to use the scoped read-only connection. The key is protected by Windows for the current desktop user.

The Bridge requests `gmail.readonly` for Gmail and `Mail.Read` for Outlook. It checks the permissions reported by Composio before enabling the connection and before each search. If those permissions are broader than mail read-only or the grant cannot be verified, the Bridge blocks the search. If the browser offers broader permissions, cancel the login. Composio stores the provider tokens and processes the searches through its cloud service. [Composio scopes](https://docs.composio.dev/docs/authentication/controlling-scopes) · [Token handling](https://docs.composio.dev/docs/authentication)

Use a project key with access to create and delete auth configs, create and delete connections, read connected accounts, and execute proxy requests. The Bridge uses separate connections for its local user. **Disconnect** removes the connection from the Bridge. Manage or revoke the cloud connection in Composio or at the mail provider. [Composio project key permissions](https://docs.composio.dev/reference/authenticating-to-composio/project-api-key-permissions)

### Direct connections

Choose **Connect Gmail directly** or **Connect Outlook directly** to use your own application registrations.

1. **Gmail.** In Google Cloud, enable the Gmail API. In **Google Auth Platform**, configure the consent screen and add the Gmail account under **Audience → Test users** if the app is external and in testing. Under **Data Access**, add `https://www.googleapis.com/auth/gmail.readonly`. Under **Clients**, create a **Desktop app** client, download its JSON file, and select it through **Email → Connect Gmail**. Keep the file outside the repository. Google may require verification to distribute an app using this scope publicly. [Google desktop credentials](https://developers.google.com/workspace/guides/create-credentials#desktop-app) · [Gmail permissions](https://developers.google.com/workspace/gmail/api/auth/scopes)
2. **Outlook.** In Microsoft Entra, register an app that supports both organizational accounts and personal Microsoft accounts. Add **Mobile and desktop applications** as a platform with redirect URI `http://localhost`. Under **API permissions**, add the delegated Microsoft Graph permission `Mail.Read`. Copy the **Application (client) ID** into **Email → Connect Outlook**. A work or school account may require organizational consent. [Microsoft app registration](https://learn.microsoft.com/en-us/graph/auth-register-app-v2) · [Microsoft Graph permissions](https://learn.microsoft.com/en-us/graph/permissions-reference#mailread)

Refresh tokens are protected by Windows for the current desktop user. **Disconnect** removes the saved connection from the Bridge. Previously displayed matches remain in the local room history.

## Email watch and Discord moderation

Open **Agents → Email watch** for separate unread-mail reports. **Schedule** enables, pauses, or runs the check on demand. The Windows Task Scheduler runs it daily at 09:00, 18:00, and 22:00 in the computer's local time while the current Windows user is signed in, even with the Bridge window closed. It reads up to eight unread messages per connected mailbox, starting with the last 24 hours on its first run and then from the previous successful check. The reports contain sender, subject, and time and stay local. Keep the checkout and Node.js at their installed paths so Windows can run the task.

In **Settings → MCPs**, native entries show their configuration scope. Global Codex and Antigravity switches update the original configuration and then read it back. Use **Connect MCP** and choose Claude Code or Qwen Code to register an HTTP MCP in that harness. The Bridge checks the name and endpoint, reuses an existing matching entry, and leaves OAuth and tool approvals to the original harness. Claude Code switches use its per-project MCP preference. Qwen Code switches use the native exclusion list at the displayed scope. Policy-managed and ambiguous registrations remain under native management. A running session may need to reload the workspace or restart to reflect a change. The DeepSeek web integration does not expose a native MCP catalog. Room imports are temporary. Bridge checks the native catalog before adding an import. A matching native connection keeps its original name and permissions. To use it in a Claude room, enable native tools for the project; isolated Claude sessions skip the import copy. If an endpoint or name is ambiguous, Bridge asks you to resolve it instead of loading another copy.

Open **Settings → Cron Jobs** to create and manage scheduled jobs in one table. Enter a name, prompt, harness, model, effort, one or more local times, and a daily or weekly recurrence. Select a row to edit, run, pause, resume, or open that job's history. Tasks use the selected signed-in harness and can consume its quota. They run while your Windows user is signed in, including when the Bridge window is closed. Each scheduled prompt runs on its own without access to project files or connected accounts. Use **Email watch** for scheduled mailbox reads.

The **Source** column also shows local automations from Codex Desktop, Claude Desktop and Antigravity. Bridge refreshes the list while the page is open. The original harness continues to own the schedule and permissions. For supported Claude Code Desktop jobs, **Edit instructions** updates the original prompt file. Use the original app to change native schedules, pause jobs, or view run history. Cloud routines and temporary conversation timers aren't listed.

Open **Agents → Discord moderation → Configure Discord**. Connect the Discord bot through Composio and save a channel ID. Send a question to ask the selected model about recent channel messages, or use **Review channel now** or `/review` for the rules-only review. The review checks up to 30 messages and can use a smaller batch when Composio limits the response. The report flags repeated text and mass mentions for manual review. The connector needs access to the channel and read history; the bot's Message Content intent controls whether text is available. The Bridge records a review report without sending messages or changing Discord.

## Ask for a second opinion

Use **Ask for a second opinion** below a room reply. Choose the reviewer and preview the text that will be sent. The review uses room permissions and resources by default. Choose **Restricted review** when you want a read-only review without shared MCPs.

## Manage MCP servers and skills

Open **Settings** using the gear at the bottom of the left sidebar. **Skills** lists installed Codex skills and personal and project skills from Claude Code. The switches save to the original harness settings. Claude Code marketplace skills are managed with their plugins. Existing Bridge skills are listed separately. In **MCPs → Connect MCP**, choose **Share in Bridge**, enter the name and URL, then select **Add MCP → Apply**. Direct registration accepts HTTPS or localhost HTTP URLs without credentials. It supplies the server to supported room agents (Claude Code, Codex and Gemini) where their session permissions allow it. If the harness already has a unique native entry for the address, the room uses that entry and its authentication when native tools are available. In Claude Code, a personal project switch can leave the native entry off while an explicitly enabled shared URL supplies the connection. When the source of a block can't be identified or Claude policy restricts MCPs, Bridge keeps the shared fallback off. You can also import an existing `mcpServers` JSON file. Shared settings apply across Bridge Rooms. For a shared HTTPS server that supports MCP OAuth, select **Account → Sign in** next to its row. If the authorization server uses a different origin, enter its HTTPS address in the dialog. Bridge stores the grant encrypted for the current Windows user and routes authenticated calls through a temporary loopback gateway. Use **Account → Disconnect** to remove the locally stored grant. An active native connection still takes priority.

The Bridge saves file references locally and applies the effective room settings to Claude Code, Codex, and Gemini on the next send. These settings are used by Bridge Rooms. Native clients and imported individual sessions continue to use their own configuration.

The Bridge registers imported MCP servers under a `bridge_` prefix. A server entry can specify a local `command`, `args`, and `env`, or a Streamable HTTP `url` and optional `headers`. Keep private configurations outside the repository. The clients apply their own approval rules. An optional `autoApprove` list names individual tools that the user wants to preapprove for that imported server. The room's read-only profile and restricted reviews exclude imported MCPs.

Shared skills in this panel send the selected Markdown as instructions. The Bridge does not install plugins or resolve a skill's bundled scripts and assets. Removing or unchecking a skill stops sending those instructions on new requests. Replies already displayed remain in the conversation.

## Control Harness Bridge with MCP

Open or reload the current version of Harness Bridge. To connect it to Codex, run this from the checkout:

```powershell
codex mcp add harness-bridge -- node (Resolve-Path 'app/Bridge MCP.mjs').Path
```

In another MCP client, configure a local stdio server with command `node` and the absolute path to `app/Bridge MCP.mjs` as its only argument. Start a new client session to load the tools.

Use `bridge_status` to see the active room and participants, `bridge_list_sessions` to find another room, and `bridge_configure_room` to choose agents and models. `bridge_send` starts the same operation as clicking Send. Use `bridge_read` to read the replies once they arrive. There are also tools for original Codex and Claude Code sessions, attachments, diagnostics, compaction, and window controls.

The MCP connects to the desktop window through a Windows named pipe restricted to the current Windows user. It uses the current room and harness permissions. Grant MCP access only to clients you trust with your session history and the ability to initiate model turns. Sends can consume each selected agent's quota or credits.

## Voice and attachments

**Read replies aloud** (**Ler respostas**) uses Windows text-to-speech. For microphone transcription and attachment processing, install Python 3.13, put `python.exe` on your PATH, and run these commands from the repository root.

```powershell
python -m pip install -r requirements-media.txt
python -c "from faster_whisper import WhisperModel; WhisperModel('base', device='cpu', compute_type='int8')"
```

The second command downloads the speech model once. Microphone transcription runs locally after that.

## License

Harness Bridge is available under the [MIT License](LICENSE). Concord MCP is an independent project by Concord AI and is also MIT-licensed. See [LICENSE-CONCORD](LICENSE-CONCORD) and the font notices in [app/Fonts](app/Fonts).

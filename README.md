<img src="docs/icon.png" width="96" alt="">

# Tempo

One small window on your Mac that shows which of your AI agents and chats are waiting for you.

<img src="docs/rail.png" width="320" alt="Tempo's rail: a badge says 2 need you. The first question is on a card with Open and Not now. Under it are an agent that stopped on a rate limit, finished work with what it came back with, and a chat gone quiet. A last line says Working 3, Earlier 2, Projects">

Run a few Claude Code and Codex sessions and some chats at once, and one of them is always stopped on a question you haven't seen. Tempo is a rail at the side of the screen that puts those first: what needs you, what came back, and what went quiet. Agents that are just working stay out of the way, in one quiet line at the bottom. The rail collapses to a pill that shows the first thing that needs you. The pill tucks against the screen edge and comes out when something new needs you.

<img src="docs/pill.png" width="320" alt="The pill: 2 need you. The first is Tempo, Build menu bar widget, waiting 6 minutes: Pick a widget layout so the build can start. And 1 more">

The pictures show Tempo as it looks on a Mac without the ChatGPT and Claude apps. Where an agent's own app is on your Mac, Tempo shows that app's icon beside the agent's name. Tempo carries no one's logo.

## What it follows

| Where the agent runs | How Tempo hears from it | What Tempo sees |
| --- | --- | --- |
| Claude Code | Hooks in `~/.claude/settings.json`, and the notes Claude Code and the Claude app keep on your sessions | The folder, the session's title, the start of your prompt, what it asks you, the start and the end of its last message. For a thread of a Claude project, the same of the last message it posted to you. Also a session that was at work or waiting before Tempo was turned on, up to three days back |
| Codex | Hooks in `~/.codex/hooks.json`, once you have trusted them in Codex | The same |
| The ChatGPT and Claude desktop apps | macOS Accessibility | Every chat the app lists in its sidebar: its title, and whether it is working, unread or waiting for you. Never a message |
| A project in the Claude app | macOS Accessibility | Each project pinned in the sidebar: its name, and whether it is running, has unread messages or is waiting for you. That covers its threads in the cloud |
| A regular Claude chat | A tool the chat can call, `notify_human` | One line: what it needs from you, or that results are ready |

What it can't see in the chat apps:

- A chat the app isn't listing, such as one inside a folded project or behind "Show more", until the app shows it.
- Anything while the app's window is minimized, or while ChatGPT shows its Settings. Behind another app is fine. If a chat or a project was working or waiting at Tempo's last look, the rail says what time that look was. Tempo catches up a few seconds after the window comes back.
- Claude's projects, while Claude's window isn't showing its sidebar on any of your Macs. After two minutes without a look, Tempo stops saying that nothing needs you. The pill says "Claude unseen" and for how long, and the rail asks you to open Claude's window with its sidebar.
- A project's question, once Claude's sidebar stops marking it. Tempo can't tell whether you answered, so the project's line says "Had a question" while it works on.
- Regular chats while the Claude app is on its Code side, which doesn't list them. Tempo keeps the last status it saw. If a chat was working then, the rail says what time that last look was. If Tempo has never seen the chat list, the rail asks you to open it once.
- Chats while the ChatGPT app is in its Codex mode, which lists Codex sessions in their place.
- A task for a chat in the ChatGPT app. Its line has its title, and its project when the app lists it under one.
- A chat's state when the ChatGPT or Claude app is not in English. Tempo knows it from the app's own words, such as "Working" and "Unread".
- A Claude project that isn't pinned in the sidebar.
- A thread in the cloud by its own title. It shows as its project's line.
- A chat you leave right after sending may go straight to finished without showing as working.

It can also show the agents on your other Mac. See [Two Macs](#two-macs).

## Install

Tempo is built for macOS 26 or later, on Apple silicon. So far it has only been run on macOS 27.

**Download it.** Get [Tempo.zip](https://github.com/rangrik/tempo/releases/latest/download/Tempo.zip), unzip it and open Tempo. It is signed and notarized. macOS asks once whether to open an app that came from the internet.

If Tempo isn't in your Applications folder yet, its first window is **First, a home for Tempo**. Press **Move Tempo**, and it moves itself there and opens again. Only from there can it open when you log in.

**Or build it.** You need Xcode 26 or later, or only its Command Line Tools.

```
git clone https://github.com/rangrik/tempo.git
cd tempo
Scripts/build-app.sh          # makes build/Tempo.app
open build/Tempo.app
```

A copy you build this way works the same, but it doesn't look for updates.

## Set up

The first time you open Tempo, a setup window comes before the rail.

<img src="docs/setup.png" width="420" alt="Setup's first page, See which AI needs you. It names Claude Code and Codex, and your chats in ChatGPT and Claude. It has a switch for Open Tempo when I log in, a Show details link, and the buttons Turn on Tempo and Not now">

1. **Turn on Tempo.** The window names what it found on your Mac: Claude Code and Codex, and the ChatGPT and Claude apps. To hear from them, Tempo adds a few lines to their settings files, and copies each file into `~/.tempo/copies` first. **Show details** has the exact lines. Nothing is written until you press **Turn on Tempo**.
2. **Do the few things only you can do.** The window lists them and opens one at a time. Each has a button that takes you to the right place, and **Skip** or **I've done this** beside it.
   - **Get told when something needs you.** macOS asks whether Tempo may send notifications.
   - **Open Tempo when you log in.** It is listed when the switch on the first page was on. If macOS opens its Settings, switch on Tempo there.
   - **Let Tempo see your list of chats.** macOS asks you to allow Tempo under Accessibility. That permission covers every app, but Tempo looks only at ChatGPT and Claude.
   - **Say yes to Tempo in Codex.** Codex runs no new hook until you say so, and until then Tempo hears nothing from Codex. The next time Codex starts in a terminal it shows **Hooks need review** and counts Tempo's 6 hooks as new. Choose **Review hooks**, or **Trust all and continue** if they are the only new ones. If you skipped that screen, type `/hooks`. In the ChatGPT app, open Settings, then **Hooks** under Coding, and open the **User config** row. The app shows hooks by number, such as "Hook 1", so look for the ones that need review and run `tempo-emit`. Trust those, or press **Trust all** if they are the only ones that need review. This step ticks itself once Tempo hears from Codex.
   - **Ask Claude to speak up.** Press **Copy the text**. In the Claude app, open Settings, Your Claude, Instructions and paste it. Then quit Claude and open it again. From then on a regular chat can tell Tempo when it needs you.

<img src="docs/setup-steps.png" width="420" alt="Setup's second page, Tempo is on. Two steps are ticked: Get told when something needs you, and Open Tempo when you log in. The third is open: Let Tempo see your list of chats, with the buttons Open Settings and Skip. Two more wait under it, and Finish later is at the bottom">

**Finish later** closes the window, and **Finish Setting Up…** in Tempo's menu brings it back. If you pressed **Not now** on the first page, the rail has a **Set up Tempo** button.

Claude Code needs version 2.1.335 or later.

Start an agent, and it is in the rail. For Tempo's menu, click the metronome in the menu bar.

## Using it

<img src="docs/demo.gif" width="344" alt="Tempo with made-up agents, in five pictures: a calm rail, the rail after a question arrives on a card, the Projects list open, the rail collapsed to a pill, and Find with every agent of the last two weeks">

- The card at the top is the first thing that needs you. **Open** takes you to that agent, and **Not now** puts it off for two hours.
- Under the card are the other asks, then finished work with the first words of what it came back with, then anything that went quiet. Click a line to go to the app that agent runs in.
- Hold the pointer over a line for a check button that marks it as handled or seen. A right-click has the same, and **Mute** for the line's project.
- The last line keeps the rest out of the way. Press a word to open its list:
  - **Working**: agents that are at work and ask nothing.
  - **Earlier**: work that finished more than an hour ago.
  - **Put off**: what you pressed **Not now** on, each with **Bring back**.
  - **Projects**: every project, each with **Open** and **Mute**. Open goes to one of the project's chats, and to one that needs you when there is one. A muted project shows nothing in the rail and sends no notification until you press **Unmute**. While a project is muted, the word reads **Muted**.
- Open goes straight to a chat in the Claude app, and to a Claude Code session that claude.ai shows. For a project in the Claude app it uses the project's link, or presses the project's row in Claude's sidebar. In the ChatGPT app it can only bring the app forward. When Tempo can't get to a chat or a project, it says so, and you pick it in the sidebar.
- Tempo sends a notification when an agent starts to need you, stops on an error or goes quiet.

<img src="docs/projects.png" width="320" alt="The rail with its Projects list open: atlas-web, ledger and Tempo, each with an Open and a Mute button">

Where the rail sits, and how much of it shows:

- Drag the pill, or the open rail by its top, to either side of any screen, at any height. **Move To** in Tempo's menu has the four corners.
- The pill tucks against the screen edge, so that only its end shows. It comes out when the pointer reaches it, and it comes out and shakes when something new needs you.
- **Keep Out of the Way** in the menu has three switches, all on at first:
  - **Shrink When Nothing Needs You**: the tucked pill shows only a sliver until there is news.
  - **Hide Finished Work**: finished work alone is not news, so it doesn't bring the pill out of that sliver.
  - **Fold When You Click Elsewhere**: the open rail collapses to the pill when you click in another app.
- **Style** in the same menu picks one of two looks. Headline, in the pictures above, leads with the first thing that needs you. Stack counts the agents by state, on the pill and in the rail.
- **Hide** takes the rail off the screen. **Show the Rail**, or opening Tempo again, brings it back.
- **Open at Login** is in the menu too.

<img src="docs/stack.png" width="596" alt="The Stack style. The pill has a line for each state: 2 need you in Tempo and atlas-web, 1 gone quiet in ledger, 1 done in atlas-web, 3 working in Tempo, ledger and a chat. The rail lists the same agents under those four headings, with the question's card under need you">

## Find

<img src="docs/find.png" width="320" alt="Find: nine agents from two Macs, grouped by project and task, the newest first">

The rail shows what is live. Find lists every agent of the last two weeks, from both Macs, the newest first. They are grouped by project, and by task when two agents share a git branch. An agent alone on its branch has the branch on its own line.

- Open it with the green button at the top of the rail, **Find…** in the menu bar, or Control-Option-Command-T (⌃⌥⌘T) from any app. With VoiceOver on, those keys belong to VoiceOver, so use the button or the menu.
- Type to narrow the list by task, project, agent or Mac.
- The arrow keys and Return open one. Escape leaves.

Chats that Tempo has only seen listed in an app's sidebar come last, with no time.

## Two Macs

Both Macs need Tempo and have to be on the same [Tailscale](https://tailscale.com) network.

1. On one Mac, choose **Other Mac**, then **Show a Pairing Code…** from Tempo's menu.
2. On the other, choose **Other Mac**, then **Enter the Other Mac's Code…** and type or paste it. A code works once, for ten minutes.

From then on each rail shows both Macs' agents, and a question from the other Mac says which Mac it is on.

- A chat in the ChatGPT or Claude app, or a project in the Claude app, is on both Macs, so Tempo shows it once, with the same status on each, and Open uses the app on the Mac you are at.
- An agent that runs on one Mac, such as Codex in a terminal, opens on that Mac. A Claude Code session that claude.ai can also show opens from either.
- Only the Mac you are using sends the notification. If you have not touched either for five minutes, both do.

## Updates

Tempo looks for a newer version when it opens, and every six hours after that. It asks GitHub for this repository's latest release, and sends nothing about you or your agents. When there is a newer one, the rail's last line says so and has an **Update** button, and Tempo's menu has **Update Tempo and Reopen**. Nothing is installed until you press one of them.

Tempo then downloads the release and checks three things: that it was signed by the same maker as the copy you run, that Apple notarized it, and that it is the version it says it is. If one of them fails, the download is thrown away and the rail says why. Otherwise the new version takes the old one's place and opens.

## What Tempo keeps, and what leaves your Mac

- Everything Tempo saves is in `~/.tempo`, which only your user can read.
- Its log holds 14 days of short lines: the first 120 characters of a prompt, what an agent asked, and the start and the end of its last message, at most 200 characters of the start and 600 of the end. A thread of a Claude project speaks to you through a tool, so for it that is the last message it posted to you. Keys, tokens and passwords in the common shapes are replaced with `[hidden]` before a line is written. No filter catches every secret, so for work that must stay out, list its folder as private, as the last line here says.
- Tempo never opens a transcript, and never reads a message in a chat app. Claude Code hands its hook each prompt, the agent's last reply and the tool calls it just made. From those Tempo keeps the short lines above, and the id of a Claude project when a prompt begins with that project's own wrapper.
- To read the Claude app's sidebar, Tempo asks the app to describe its pages the way it does for a screen reader. It asks the app to stop when you turn off **Follow … Chats** in Tempo's menu.
- Tempo reads the notes that Claude Code and the Claude app keep on your sessions, in `~/.claude/sessions` and in the Claude app's `claude-code-sessions` folder. From them it takes a session's title, state, times and link, never a conversation.
- There is no tracking, and nothing about you or your agents goes to a server. Tempo connects to two places only. It asks GitHub whether there is a newer release, as [Updates](#updates) says. And once you have paired two Macs, it sends its list from one to the other. That goes straight between them over Tailscale, encrypted with a key made from the pairing code.
- To keep some work off the rail and off your other Mac, list its folders in `~/.tempo/private`, one on each line. Agents working there show only as "Private".

## Remove it

1. In Tempo's menu, switch off **Open at Login** if it is on.
2. In the same menu, choose **This Mac's Connection…**, then **Disconnect…**, then **Disconnect**. Tempo takes its own lines out of your settings files and leaves your other hooks as they were.
3. Quit Tempo. Delete the app and the `~/.tempo` folder.
4. If you pasted Tempo's text into Claude's instructions, delete it there.

## Work on it

Swift 6, SwiftUI and AppKit, and no other packages.

```
Scripts/build-app.sh          # makes build/Tempo.app
swift test
```

To see the design with made-up agents, run `build/Tempo.app/Contents/MacOS/Tempo --sample typical` (or `guessed`, `calm`, `silent`, `busy`, `collapsed`, `find`). Add `--stack` for the Stack style. `--replay <folder>` draws a copy of a real Tempo folder instead.

To try the real app without touching your own settings, give it a spare folder to treat as home:

```
TEMPO_HOME=/tmp/tempo-try/.tempo TEMPO_USER_FOLDER=/tmp/tempo-try build/Tempo.app/Contents/MacOS/Tempo
```

If Swift can't find the SDK, unset `SDKROOT`. `Scripts/release.sh` makes the signed and notarized zip for a release.

How the parts fit together, and the rules for changing them, are in [AGENTS.md](AGENTS.md).

## License

[MIT](LICENSE). The Fredoka typeface is under the [SIL Open Font License](Sources/TempoUI/Resources/Fredoka-OFL.txt).

Tempo is an independent project. It is not made by, or tied to, Anthropic or OpenAI.

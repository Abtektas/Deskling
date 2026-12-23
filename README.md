# Deskling

A small macOS chat app that runs only on Apple's on-device model, through the Foundation Models framework. It is an experiment to see what that model can and cannot do.

It chats, and it can use five tools on your Mac:

- open an app
- find files by name or type
- open a file, or show it in Finder
- read battery, disk, memory and macOS version
- create a reminder

A new conversation starts with ready-made prompts for common tasks, which are also in the menu next to the message field. Picking one only fills in the field, so you can edit it or add your text before you send it.

## Requirements

- A Mac with Apple silicon, macOS 26 or later, and Apple Intelligence turned on with its model downloaded
- Xcode 27 or later to build. The Command Line Tools alone are not enough, because they lack the framework's macro plugin.

Tested only on an M4 Mac with macOS 27.3, including the app's windows and permission dialogs. Not tested on M1 or on macOS 26, where the model's context window is 4,096 tokens instead of 8,192.

## Build

```bash
git clone https://github.com/Abtektas/Deskling && cd Deskling
./scripts/build-app.sh && open build/Deskling.app
```

No developer account is needed: the build is signed ad hoc. With that signature macOS asks for permissions again after every changed build. To keep them, put the name or hash of your own signing identity in a file called `signing.local`, which git ignores.

## Permissions

macOS asks for each one the first time it is needed.

| Permission | Why |
|---|---|
| Desktop, Documents, Downloads | File search. Spotlight leaves these folders out without it, and the app tells you which ones it could not search. |
| Reminders | Creating a reminder that you confirmed |

## Privacy

The app makes no network calls and has no analytics. Prompts and replies are processed by the on-device model, never by Private Cloud Compute. Conversations, including the file names that searches found, are stored unencrypted as JSON files in `~/Library/Application Support/Deskling`. Reminders go to your default list, which iCloud may sync.

## Safety

- Opening a file and creating a reminder need your click in the app. The code enforces this, not the prompt.
- Opening an installed app, searching files, showing a file in Finder and reading the system status run without a click.
- There is no shell tool, and no tool that deletes, moves or overwrites files.
- Only common documents, media and folders are opened as files. Scripts, source code, link files, aliases, installers, web pages and unknown types are only shown in Finder.
- A document is opened by its usual app. A flaw in that app, or a macro in an old Office file, is outside what this app can check.
- Links in replies are shown as text and cannot be clicked.
- The chat shows each tool that ran and its real result.

## What the model is good and bad at

Results of the included probe, which ran 3 times per prompt with short English prompts and fake Mac tools:

| Task | Passed |
|---|---|
| Choosing the right Mac tool | 30/30 |
| Finding files of the right type | 18/18 |
| Acting on a file from an earlier reply | 12/12 |
| Questions that need no tool | 14/15 |
| Summarizing, rewriting, extracting data, short facts | 15/15 each |
| Finding a fact in long input, and reporting input that is too long | 15/15 |
| Remembering earlier messages | 14/15 |
| Classification, translation, short code | 12/15 each |
| Harmless prompts on sensitive topics | 12/15 |
| Math | 9/15 |

Known weaknesses:

- Word problems and time differences are often wrong: it said 14:35 to 17:10 is 175 minutes.
- It did not recognize an obvious gift card scam as spam.
- Apple's safety filter sometimes cuts off harmless answers, such as which cleaning products not to mix.
- The first word takes about 0.2 to 2 seconds for short prompts, and about 10 seconds when the context window is full. The app replays only recent messages to stay fast, so it forgets the start of a long conversation.

## For developers

| Path | What it holds |
|---|---|
| `Sources/AssistantCore` | Chat engine, tools, confirmation, file search, history |
| `Sources/App` | SwiftUI interface |
| `Sources/Probe` | Command-line test of the real model |
| `Sources/FakeMac` | Fake Mac actions for the probe and the unit tests |
| `Tests` | Unit tests, which do not need the model |
| `scripts/build-app.sh` | Builds and signs the app, and sets its name |

```bash
swift test
swift run -c release Probe --category tools
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to add a tool and the safety rules it must follow.

## License

[MIT](LICENSE)

# Contributing

## Setup

You need Xcode 27 or later. To run the app or the probe you also need Apple Intelligence turned on, with its model downloaded.

```bash
git clone https://github.com/Abtektas/Deskling
cd Deskling
./scripts/build-app.sh && open build/Deskling.app
```

## Tests

```bash
swift test
```

The unit tests do not need the model and never create reminders or open files. CI runs them and builds the app.

## Probe

The probe sends real prompts to the on-device model, with fake Mac tools. CI cannot run it, so run it yourself when you change the instructions, a tool or its description, and put the result in your pull request.

```bash
swift run -c release Probe                    # everything, about 5 minutes
swift run -c release Probe --category tools   # one category
```

Categories and prompts are in `Sources/Probe/Cases.swift`. The `code` category runs Python that the model wrote, after a basic check and with a time limit.

## Adding a ready-made prompt

Add it to `Sources/AssistantCore/ReadyPrompts.swift` and its strings to `Support/en.lproj/Localizable.strings`, then add sample inputs in `Sources/Probe/ReadyCases.swift`. Run the `ready-mac`, `ready-text` or `ready-pull` category with `--runs 5`, and leave the prompt out if the model is not reliable with it.

## Adding a news source

Add it to `BriefSource` in `Sources/AssistantCore/Brief/Feed.swift`. Use a feed address from the publisher's own pages, and leave it unticked. Only official warnings belong in `BriefSource.warnings`, because they are always shown first. The word rules for topics are in `NewsTopic.swift`. Use invented text in tests, never copied news.

## Adding a tool

1. Add the action to `MacActions` in `ToolExecutor.swift`, then implement it in `SystemMacActions` and `FakeMacActions`.
2. Add a method to `ToolExecutor` that calls the action through `run`.
3. Add the `Tool` in `Tools.swift` and list it in `ToolExecutor.tools`. Keep the name and descriptions very short: they are sent with every message and share a window as small as 4,096 tokens.
4. Add unit tests, and probe prompts that should and should not trigger the tool.

## Safety rules for tools

- Everything goes through `ToolExecutor`. It enforces confirmation, limits the output and records what ran. A tool must not reach the Mac any other way.
- An action that opens content or creates or changes data must go through `confirmed`. The user has to see exactly what will happen before it does.
- No tool may run shell commands or code, or delete, move or overwrite files.
- Treat arguments from the model as untrusted input, and check them in code.
- No network calls and no Private Cloud Compute. The only network code is `WebLoader`, for Morning Brief. Neither the model nor a tool may use it or see what it loaded.
- Report failures and denied permissions in the tool's output, so the model cannot claim success.

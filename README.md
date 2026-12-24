![Deskling, a small desk with a face and a seedling on top. It chats, finds files and makes a Morning Brief.](art/banner.png)

# Deskling

A small macOS chat app for Apple's on-device model, through the Foundation Models framework. The model runs only on your Mac. It is an experiment to see what that model can and cannot do.

It chats, and it can use five tools on your Mac:

- open an app
- find files by name or type
- open a file, or show it in Finder
- read battery, disk, memory and macOS version
- create a reminder

A new conversation starts with ready-made prompts for common tasks, which are also in the menu next to the message field. Picking one only fills in the field, so you can edit it or add your text before you send it.

## Status of 0.1.1

An early version, meant for trying out. It adds the app icon, and the app works the same as 0.1.0.

**Works and was tested**, on one M4 Mac with macOS 27.3, by hand and with 125 unit tests:

- Chat with history, the 12 ready-made prompts, and the five tools with their confirmation
- Morning Brief at its set time, and later the same day when the app was closed at that time
- Norwegian news translated to English on the Mac

**Not tested:**

- M1, and macOS 26, where the model's context window is 4,096 tokens instead of 8,192
- Opening at login after a real restart, waking from real sleep, and a brief after the Mac was off at the set time
- The brief's notification on screen, and opening the brief by clicking it
- The note that the app is waiting for macOS while a real permission dialog is open, and the pause that keeps a double-click from allowing the next request
- The download of the translation languages
- Opening the ready-made prompts from the menu next to the message field
- VoiceOver, larger system text, and using Morning Brief with only the keyboard

**Known problems:**

- Translations can be wrong. Read against the Norwegian, 56 of 70 real items were right in English. In Turkish 43 were, so Turkish is not offered. Typical mistakes are wordplay, compound words and headlines without context.
- News can be under the wrong topic. On 250 headlines that the word rules had not been tuned on, they put 25 in a topic, and 21 of those were right. One rule changed after that count.
- The same story can appear more than once, because only equal titles are merged.
- The model is weak at arithmetic, with 9 of 15 answers right. [More results](#what-the-model-is-good-and-bad-at)
- The model sometimes copies a very long file path incompletely. The file is then reported as not found, and nothing is opened.
- The window can open smaller than you left it. It was seen while testing, and the cause is not confirmed.
- A file is checked just before it opens. A program that already runs on the Mac could still swap it in the short time between.
- The security review was not complete. A follow-up found four more small problems, which are fixed, but no review was done after those fixes.

**Missing:**

- A ready-made app to download. You build it from source, and it is not notarized.
- Mail, and photos in the news
- Ready-made sources for public bodies without a feed that we could find, such as NAV and the Norwegian police
- Chat in Nynorsk, which Apple does not list among the model's languages

## Next steps

| Step | Why | State |
|---|---|---|
| Finish the security review | Parts of the code were not covered, and nothing was reviewed after the last fixes | Not started |
| Test a real restart, sleep, and a Mac that was off at the set time | The brief is meant to be ready without opening the app | Not started |
| Test on macOS 26 and on M1 | Both should work, but the model's context window is only half as large on macOS 26 | Not started |
| Check VoiceOver, keyboard use and larger text | Nobody has tried the app with them | Not started |
| Check the notification on screen | The app sends it, but nobody has seen or clicked it yet | Not started |
| Find out why the window can open smaller | A small but visible fault | Not started |
| Merge the same story from several sources | Only equal titles are merged now | Not started |
| Better topics and translations | 21 of 25 topics and 56 of 70 translations were right | Not started |
| A ready-made, notarized app to download | Building from source needs Xcode | Idea |
| Mail summaries, and photos in the news | Both could make the brief more useful, but nothing is decided | Idea |

## Morning Brief

An optional daily page with today's events, reminders that are due or overdue, and news from the feeds you choose. It is off until you turn it on, and no source is chosen for you. Pick from a few ready-made international and Norwegian sources, Norwegian official warnings and public services, or add any RSS or Atom feed by its `https` address.

The brief is made at the time you set. If the app was closed, or the Mac was off or asleep, it is made as soon as the app runs again on the same day, and never more than once a day. With no internet connection it tries again for about 19 minutes, and then makes the brief without news. While the brief is on, closing the windows does not quit the app.

To get the brief without opening the app yourself, turn on "Open this app at login" in the brief's settings. It is off by default, and macOS lists it in System Settings > General > Login Items, where you can also turn it off. Keep the app in one place for this, for example with `./scripts/build-app.sh ~/Applications`. The model is not used here: each news item shows the publisher's own title, text and link.

The first screen looks like the front page of a newspaper and is meant to be read in half a minute: one lead story, four more from different topics, and three short ones from the last 24 hours. Beside them are up to 200 of today's events, up to 200 reminders, and the most important official warning for land. All warnings and all stories are one click away. A click on a story shows its whole text and copies its link.

**Official warnings** come from MET Norway (every current one) and Varsom (up to three days old). They cover the whole country, not only where you are. Those for ships and boats are on the page with all warnings. If any are left out, because they are older or there are more than 200, the brief says how many. The brief is made once a day, so a later warning is not in it: check met.no and varsom.no before a trip.

**Norwegian news in English** is an option in the settings, off by default. macOS translates on your Mac with Apple's Translation framework, and asks you first if it has to download the languages. A few terms that came out wrong, such as "Norgespris", stay Norwegian. A translation whose numbers don't match the original is not shown. The brief says when it holds translations, and a click on a story shows the original. For its warnings MET Norway's own English text is used. A translated warning from Varsom always comes with the original when you open it.

**Topics** are chosen by simple word rules on Norwegian headlines. The app does not pick what matters to you. We tried, with word rules and with the on-device model, and neither was good enough to hide or promote news: on 195 real items the word rules were right in 10 of 23 picks, and the model in 17 of 36.

## Requirements

- A Mac with Apple silicon, macOS 26 or later, and Apple Intelligence turned on with its model downloaded
- Xcode 27 or later to build. The Command Line Tools alone are not enough, because they lack the framework's macro plugin.

## Build

```bash
git clone https://github.com/Abtektas/Deskling && cd Deskling
./scripts/build-app.sh && open build/Deskling.app
```

No developer account is needed: the build is signed ad hoc. With that signature macOS asks for permissions again after every changed build. To keep them, put the name or hash of your own signing identity in a file called `signing.local`, which git ignores.

## Permissions

macOS asks for each one the first time it is needed. Calendar, Reminders and Notifications are also asked for when you turn on Morning Brief, which works without them.

| Permission | Why |
|---|---|
| Desktop, Documents, Downloads | File search. Spotlight leaves these folders out without it, and the app tells you which ones it could not search. |
| Reminders | Creating a reminder that you confirmed, and listing the ones due in Morning Brief |
| Calendar | Listing today's events in Morning Brief. The app never changes your calendar. |
| Notifications | Saying that the brief is ready, without its contents |

## Privacy

The app has no analytics. Prompts and replies are processed by the on-device model, never by Private Cloud Compute. Conversations are stored unencrypted as JSON files in `~/Library/Application Support/Deskling`, a folder that other user accounts cannot open. They include what the tools returned, such as file names and the titles of reminders you created in the chat. Reminders go to your default list, which iCloud may sync.

The app itself uses the network only for Morning Brief, and not while that is off:

- It connects to the feeds you chose, and once to a feed when you add it. When a feed item has no text, or only a cut-off one, it also reads the summary of that article's page, for at most 10 pages per brief.
- Those websites see your IP address, the app's name and version, and the versions of the macOS network library and system kernel. No cookies or identifiers are sent, and never your events, reminders or conversations.
- Translation happens on this Mac. Only macOS itself connects, to Apple, if you let it download the languages.
- The latest brief is stored unencrypted in the same folder, together with your sources, but without your events and reminders. Those are read again each time the brief is shown. Turning the brief off deletes the stored brief and keeps your sources.
- The app writes one kind of line to the macOS system log: whether notifications are allowed, and when its last ones were delivered. Nothing about their contents or yours.

## Safety

- Opening a file and creating a reminder need your click in the app. The code enforces this, not the prompt. A long path or title has to be read to its end before you can allow it.
- Opening an installed app, searching files, showing a file in Finder and reading the system status run without a click.
- There is no shell tool, and no tool that deletes, moves or overwrites files.
- Only common documents and media are opened. A folder that you allow is selected in Finder, not opened. Scripts, source code, link files, aliases, installers, web pages and unknown types are only shown in Finder.
- A document is opened by its usual app. A flaw in that app, or a macro in an old Office file, is outside what this app can check.
- Links in replies are shown as text and cannot be clicked.
- News text is untrusted. It is shown as plain text, never reaches the model or a tool, and its links cannot be clicked. The full address of a link shows when you point at "Copy link".
- Morning Brief accepts only `https`, stays on the website of the feed (the same host name, with or without `www.`), and refuses addresses on this Mac or a local network, also after a redirect. A host name is checked just before the connection. If it changes to a local address in between, the request is still sent, but the answer is thrown away. Behind a proxy this second check is not possible.
- The chat shows each tool that ran and its real result. A long result starts folded, with a button that shows all of it.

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
| `Sources/AssistantCore/Brief` | Morning Brief: sources, feed reader, network rules, schedule, translation, first screen |
| `Sources/App` | SwiftUI interface |
| `Sources/Probe` | Command-line test of the real model |
| `Sources/FakeMac` | Fake Mac actions for the probe and the unit tests |
| `Tests` | Unit tests, which do not need the model |
| `art` | Sources of the app icon and the picture above |
| `scripts/build-app.sh` | Builds and signs the app, and sets its name |

```bash
swift test
swift run -c release Probe --category tools
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to add a tool and the safety rules it must follow.

## License

[MIT](LICENSE)

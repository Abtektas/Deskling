![Deskling, a small desk with a face and a seedling on top. It chats, finds files and makes a Morning Brief.](art/banner.png)

# Deskling

A small macOS chat app for Apple's on-device model, through the Foundation Models framework. The model runs only on your Mac. It is an experiment to see what that model can and cannot do.

It chats, and it can use six tools on your Mac:

- open an app
- find files by name or type
- open a file, or show it in Finder
- read battery, disk, memory and macOS version
- create a reminder
- calculate: numbers with + - * / %, brackets, and the minutes between two times

A new conversation starts with ready-made prompts for common tasks, which are also in the menu next to the message field. Picking one only fills in the field, so you can edit it or add your text before you send it. "Make Text Bigger" in the View menu makes the text of the whole app up to 50% larger.

## Status

Version 1.0.3 does what this page describes, and was tested on one M4 Mac with macOS 27.3. Not tested are clicks and arrow keys on the new pages of the brief, M1, macOS 26, a Mac that is asleep or off at the time of the brief, a person using VoiceOver, and "Open Anyway" and the permissions of the downloaded app on another Mac. It had a light security review, not a full scan.

The [roadmap](ROADMAP.md) lists what works, the known problems, what is not tested or missing, and what comes next.

## Morning Brief

An optional daily page with today's events, reminders that are due or overdue, and news from the feeds you choose. It is off until you turn it on, and no source is chosen for you. Pick from ready-made international, Norwegian and other Nordic sources, Norwegian official warnings and public services, or add any RSS or Atom feed by its `https` address.

The brief is made at the time you set. If the app was closed, or the Mac was off or asleep, it is made as soon as the app runs again on the same day, and never more than once a day. With no internet connection it tries again for about 19 minutes, and then makes the brief without news. While the brief is on, closing the windows does not quit the app.

To get the brief without opening the app yourself, turn on "Open this app at login" in the brief's settings. It is off by default, and macOS lists it in System Settings > General > Login Items, where you can also turn it off. Keep the app in one place for this, for example with `./scripts/build-app.sh ~/Applications`. The model is not used here: each news item shows the publisher's own title, text and link.

The first screen is a page of coloured cards. At the top are the date, one line that sums up the day, and one top story. Beside it are the most important official warning for land, today's events, and the reminders due today or in the last 7 days. Older ones are only counted. If there are more than 200 events or reminders, the brief says how many are left out. Below is a card for each section of the news with its first three stories: crime and accidents, weather and travel, politics and society, money and work, health and science, sport, culture and people, the world, and more stories for the rest. In a card, what most sources report comes first, then the newest. Each section has its own colour and symbol, always together with its name. A click on a card opens the page of its section, with all titles on the left and their texts on the right, and the left and right arrow keys go to the next section. A click on a story shows its whole text and copies its link.

**The same story from several sources** is shown once. The others are named under it, and a click shows their own titles, texts and links, so nothing is dropped. Plain rules compare the words of the titles and texts. The same article is always one story. Reports of one event in other words take one place too, and a click shows them under "More on this" with their own titles, texts and links. This second step can be wrong: on two days of real news that the changes in 1.0.3 were not tuned on, it put away 46 of 51 repeats, and no story under the wrong one, as judged by an AI model. With the rules of 1.0.2 it was 43. On two earlier days, 2 of 404 stories were put under the wrong one. Official warnings are never joined.

**What you could already read does not come again.** A story that was in the brief of an earlier day is left out, also when its title was changed or another source has it in nearly the same words. New reports about an old event still come. A brief that you never had on screen does not count, and official warnings that are still valid always stay. The brief says how many stories it left out.

**Official warnings** come from MET Norway (every current one) and Varsom (up to three days old). They cover the whole country, with those for ships and boats on the page with all warnings, until you choose one county under "Warnings for" in the settings. MET Norway is then asked only for that county's warnings on land. Varsom has one list for the whole country, so its warnings are filtered by the places they name: one that names only other parts of the country is left out, and one that names no place is kept. If the chosen county has no warnings, the brief says so, but only when every warning source could be read. If any are left out, because they are older, for other places, or more than 200, the brief says how many. The brief is made once a day, so a later warning is not in it: check met.no and varsom.no before a trip.

**Norwegian news in English** is an option in the settings, off by default. macOS translates on your Mac with Apple's Translation framework, and asks you first if it has to download the languages. Some names and terms that came out wrong, such as "Norgespris", "Vipps" and the names of parties, stay Norwegian. NRK stays Norwegian unless you also turn on "Translate NRK too": NRK asks that the titles and texts of its feeds are not changed, and a translation on your Mac is your own choice. A translation whose numbers don't match the original, or that turns a Norwegian mil (10 km) into a mile, is not shown. The brief says when it holds translations, and a click on a story shows the original. For its warnings MET Norway's own English text is used. A translated warning from Varsom always comes with the original when you open it.

**Nordic news, Norway first** is a choice under "News about" in the settings. The default is everywhere. With it, the top story is from Norway, the sections about a subject hold only Norwegian news, and the neighbouring countries and the rest of the world get a card each after them. Nothing is dropped, and official warnings stay as they are. Plain rules choose the country of a story: its source first, then the publisher's section, then the places, companies and people that it names. They can be wrong. On 120 real stories that the rules had not been tuned on, 6 of 29 world stories stayed with the Norwegian news, and 2 of 78 stories from Norway or its neighbours were put with the world news. [More numbers](ROADMAP.md#known-problems)

**Sections** come from the publisher where it names one, in the address or the categories of a story, and from simple word rules on the Norwegian text where it does not. They can be wrong. On 180 real stories that the rules had not been tuned on, 156 were in a right section, 10 in a wrong one and 14 in none, as judged by an AI model. With the rules of 1.0.2 it was 145, 11 and 24. One rule was corrected after that count. The app does not pick what matters to you. We tried, with word rules and with the on-device model, and neither was good enough to hide or promote news: on 195 real items the word rules were right in 10 of 23 picks, and the model in 17 of 36.

## Requirements

- A Mac with Apple silicon, macOS 26 or later, and Apple Intelligence turned on with its model downloaded
- Xcode 27 or later, only if you build the app yourself. The Command Line Tools alone are not enough, because they lack the framework's macro plugin.

## Download

1. Download `Deskling-<version>.zip` from the [latest release](https://github.com/Abtektas/Deskling/releases/latest) and unpack it.
2. Move Deskling to the Applications folder and open it. macOS says that it could not check the app. Close that message.
3. Open System Settings > Privacy & Security, scroll down to the message about Deskling and click "Open Anyway".

The app is not notarized by Apple, because that needs a paid membership, so macOS warns about it. If you don't want to trust the file, build the app from source as described below.

The file is built by GitHub from the code of the release, not on a private Mac. To see whether you have the same file, compare its SHA-256 with the one in the release notes:

```bash
shasum -a 256 ~/Downloads/Deskling-*.zip
```

There is no automatic update. To update, quit Deskling, download the new version and replace the old one. Your conversations and settings stay. macOS may ask for the permissions again, and for "Open Anyway".

## Build

```bash
git clone https://github.com/Abtektas/Deskling && cd Deskling
./scripts/build-app.sh && open build/Deskling.app
```

To update, run `git pull` and build again.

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
- If you choose a county for official warnings, MET Norway is asked for that county, so it learns which one you chose. Varsom does not.
- Those websites see your IP address, the app's name and version, and the versions of the macOS network library and system kernel. No cookies or identifiers are sent, and never your events, reminders or conversations.
- Translation happens on this Mac. Only macOS itself connects, to Apple, if you let it download the languages.
- The latest brief is stored unencrypted in the same folder, together with your sources, but without your events and reminders. Those are read again each time the brief is shown. So that no story comes twice, the titles, the first 600 characters of the texts and the links of the stories in your briefs are kept there too, each until 7 days after a feed last had it. Turning the brief off deletes the stored brief and this list, and keeps your sources.
- The app writes one kind of line to the macOS system log: whether notifications are allowed, and when its last ones were delivered. Nothing about their contents or yours.

## Safety

- Opening a file and creating a reminder need your click in the app. The code enforces this, not the prompt. A long path or title has to be read to its end before you can allow it.
- Opening an installed app, searching files, showing a file in Finder, reading the system status and calculating run without a click.
- The calculator is a small parser of its own. It knows only numbers and times, and runs nothing.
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
| Finding files of the right type, with a short answer | 15/18 |
| Acting on a file from an earlier reply | 18/18 |
| Questions that need no tool | 15/15 |
| Summarizing, rewriting, extracting data, short facts | 15/15 each |
| Finding a fact in long input, and reporting input that is too long | 15/15 |
| Remembering earlier messages | 13/15 |
| Classification | 14/15 |
| Short code | 13/15 |
| Translation | 12/15 |
| Harmless prompts on sensitive topics | 10/15 |
| Arithmetic with the calculator, as in the app | 29/36 |
| The same prompts without the calculator | 15/36 |

Known weaknesses:

- It sometimes calculates in its head instead of using the calculator, and is then often wrong: it said 98765 - 4321 is 55554. The chat shows when the calculator ran. The wording of the tool was chosen with these same prompts, so other prompts may do worse.
- With very long file paths, it copied them into an answer that should have been short.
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

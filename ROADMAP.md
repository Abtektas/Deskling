# Roadmap

What Deskling can do, what is wrong or missing, and what comes next. This page describes version 0.3.0, an early version meant for trying out. There are no dates, because none are planned.

## What is there

Tested on one M4 Mac with macOS 27.3, by hand and with 148 unit tests:

- Chat with Apple's on-device model, with saved conversations and 12 ready-made prompts
- Five tools on the Mac: open an app, find files, open or show a file, read the system status, create a reminder. Opening a file and creating a reminder wait for your click.
- Morning Brief: a daily front page with events, reminders, official warnings and news from the sources you choose. It is made at its set time, or later the same day when the app was closed at that time.
- In the brief: official warnings for one county or all of Norway, a colour for each kind of content, the day in one line, a way to jump to a topic, and reminders from today and the last 7 days, with older ones counted
- A window that keeps its size and place after it is closed, after the app is quit and after a new version is installed
- Opening at login: after a real restart the app opened by itself, and the brief it had missed was ready 12 seconds later.
- Norwegian news translated to English on the Mac
- A choice of Nordic news with Norway first, and ready-made sources for it, six of them in English
- NRK's news stays Norwegian unless you choose its translation separately, because NRK asks that its titles and texts are not changed
- An app to download, built by GitHub from the code of the release
- An app icon

## What comes next

In this order. Step 3 has been started.

| # | Step | Why |
|---|---|---|
| 1 | Test a Mac that is asleep, or off, at the set time | The brief is meant to be ready without opening the app. In the restart test the Mac was on at the set time, and only the app was closed. |
| 2 | Test on macOS 26 and on M1 | Both should work, but the model's context window is only half as large on macOS 26 |
| 3 | Finish the check of VoiceOver, keyboard use and larger text | What VoiceOver is given was read by a program, and the reading order was corrected. No person has tried the app with VoiceOver, keyboard use is only partly checked, and larger text not at all. |
| 4 | Check the notification on screen | The app sends it, but nobody has seen or clicked it yet |
| 5 | Merge the same story from several sources | Only equal titles are merged now |
| 6 | Better topics and translations | Some are wrong, see the known problems below |
| 7 | A full security scan, best after the next large change | Only a light review was done so far, see [Security](#security) |

**Ideas, not decided:**

- Notarization by Apple, so that macOS opens the downloaded app without a warning. It needs a paid membership.
- Mail summaries in the brief
- Photos in the news

## Known problems

**Morning Brief**

- Translations can be wrong. Read against the Norwegian, 56 of 70 real items were right in English. In Turkish 43 were, so Turkish is not offered. Typical mistakes are wordplay, compound words and headlines without context.
- News can be under the wrong topic. On 250 headlines that the word rules had not been tuned on, they put 25 in a topic, and 21 of those were right. One rule changed after that count.
- The same story can appear more than once in the lists. The first screen leaves out a story whose title shares two words with one that is already there, or that a third title links to it. Two reports with quite different titles can still both be shown.
- With Nordic news chosen, the country of a story can be wrong. The rules were checked on real stories, sorted by hand by an AI model before the rules ran:

  | Stories | World news that stayed with Norway | Norwegian or Nordic news put with the world |
  |---|---|---|
  | 100, used to make the rules | 5 of 38 | 0 of 56 |
  | 207 others, first run | 5 of 18 | 3 of 159 |
  | The same 207, after the rules were changed | 3 of 18 | 3 of 159 |
  | 120 others, not seen before | 6 of 29 | 2 of 78 |

  The rest was unclear or concerned both. World stories that stay mostly name no country, such as those about films or people. The rules know Norwegian and English names, and a feed in another language is judged by the end of its address.
- Denmark has no source of its own, so its news comes only from the others. macOS can translate Danish, but of 20 real items from DR only 12 were right in English.
- With a county chosen, Varsom's warnings are filtered by words. One that names only a town or valley in another county is still shown, and one that names a neighbouring county but reaches yours is not.

**Chat and tools**

- The model is weak at arithmetic, with 9 of 15 answers right. [More results](README.md#what-the-model-is-good-and-bad-at)
- The model sometimes copies a very long file path incompletely. The file is then reported as not found, and nothing is opened.
- A file is checked just before it opens. A program that already runs on the Mac could still swap it in the short time between.

**Accessibility**

- The menu with the ready-made prompts next to the message field was missing from what VoiceOver is given. The cause is not known. The same prompts in an empty conversation are there.

## Not tested

Besides steps 1 to 4 above:

- The note that the app is waiting for macOS while a real permission dialog is open, and the pause that keeps a double-click from allowing the next request
- The download of the translation languages
- The downloaded app on another Mac. Here a test copy with the same signature was blocked at first, as expected. "Open Anyway", and the permissions of the downloaded app, still need a person to click. Opening at login could be turned on with such a signature in a small test program.
- Opening the ready-made prompts from the menu next to the message field
- The new page of the brief in the real window: clicks, keyboard and VoiceOver. So far it was only drawn off-screen, light and dark, wide and narrow.
- The setting for the county of the official warnings, clicked by hand
- The setting "News about", the "Nordic" section and the page with other world news in the real window. They were drawn off-screen with real news.
- Nordic news on a normal weekday with every source. The news was from Christmas week, and three large sources were missing from the one weekday that was tried.
- The look of the app icon in Finder and the Dock
- The rule that a long confirmation must be read to its end before you can allow it has no automatic test

## Security

A light review is done. All of the app's code was read once, by an AI model, including the last fixes of 0.1.1. The changes in 0.2.0 and 0.3.0 had only a short review by the AI model that wrote them. The one of 0.2.0 led to four small fixes. Together with a full scan that did not finish, it found 13 problems, 1 of medium and 12 of low severity. All have a fix. Of one, the short time between checking and opening a file, a small part remains, as listed under the known problems.

This is not a full scan. Still to do:

- A full scan that runs to its end
- A second, independent check of the findings
- Trying attacks on the running app. So far the code was read and the unit tests were run.

## Missing

- Notarization of the app to download, and automatic updates
- Mail, and photos in the news
- Ready-made sources for public bodies without a feed that we could find, such as NAV and the Norwegian police
- Chat in Nynorsk, which Apple does not list among the model's languages

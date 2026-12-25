# Roadmap

What Deskling can do, what is wrong or missing, and what comes next. This page describes version 0.1.1, an early version meant for trying out. There are no dates, because none are planned.

## What is there

Tested on one M4 Mac with macOS 27.3, by hand and with 136 unit tests:

- Chat with Apple's on-device model, with saved conversations and 12 ready-made prompts
- Five tools on the Mac: open an app, find files, open or show a file, read the system status, create a reminder. Opening a file and creating a reminder wait for your click.
- Morning Brief: a daily front page with events, reminders, official warnings and news from the sources you choose. It is made at its set time, or later the same day when the app was closed at that time.
- Opening at login: after a real restart the app opened by itself, and the brief it had missed was ready 12 seconds later.
- Norwegian news translated to English on the Mac
- An app icon

After 0.1.1, not in a release yet: official warnings for one county instead of the whole country, colours and clearer sections in the brief, a way to jump to a topic, and reminders only from today and the last 7 days instead of every one that was never done. Version 0.1.1 does not have these.

## What comes next

In this order. No step has been started.

| # | Step | Why |
|---|---|---|
| 1 | Test a Mac that is asleep, or off, at the set time | The brief is meant to be ready without opening the app. In the restart test the Mac was on at the set time, and only the app was closed. |
| 2 | Test on macOS 26 and on M1 | Both should work, but the model's context window is only half as large on macOS 26 |
| 3 | Find out why the window can open smaller | A small but visible fault |
| 4 | Check VoiceOver, keyboard use and larger text | Nobody has tried the app with them |
| 5 | Check the notification on screen | The app sends it, but nobody has seen or clicked it yet |
| 6 | Merge the same story from several sources | Only equal titles are merged now |
| 7 | Better topics and translations | Some are wrong, see the known problems below |
| 8 | A full security scan, best after the next large change | Only a light review was done so far, see [Security](#security) |

**Ideas, not decided:**

- A ready-made, notarized app to download, so that nobody needs Xcode
- Mail summaries in the brief
- Photos in the news

## Known problems

**Morning Brief**

- Translations can be wrong. Read against the Norwegian, 56 of 70 real items were right in English. In Turkish 43 were, so Turkish is not offered. Typical mistakes are wordplay, compound words and headlines without context.
- News can be under the wrong topic. On 250 headlines that the word rules had not been tuned on, they put 25 in a topic, and 21 of those were right. One rule changed after that count.
- The same story can appear more than once.
- With a county chosen, Varsom's warnings are filtered by words. One that names only a town or valley in another county is still shown, and one that names a neighbouring county but reaches yours is not.

**Chat and tools**

- The model is weak at arithmetic, with 9 of 15 answers right. [More results](README.md#what-the-model-is-good-and-bad-at)
- The model sometimes copies a very long file path incompletely. The file is then reported as not found, and nothing is opened.
- A file is checked just before it opens. A program that already runs on the Mac could still swap it in the short time between.

**Window**

- It can open smaller than you left it. This was seen while testing, and the cause is not confirmed.

## Not tested

Besides steps 1, 2, 4 and 5 above:

- The note that the app is waiting for macOS while a real permission dialog is open, and the pause that keeps a double-click from allowing the next request
- The download of the translation languages
- Opening the ready-made prompts from the menu next to the message field
- The new page of the brief in the real window: clicks, keyboard and VoiceOver. So far it was only drawn off-screen, light and dark, wide and narrow.
- The setting for the county of the official warnings, clicked by hand
- The look of the app icon in Finder and the Dock
- The rule that a long confirmation must be read to its end before you can allow it has no automatic test

## Security

A light review is done. All of the app's code was read once, by an AI model, including the last fixes of 0.1.1. The changes after it had only a short review by the AI model that wrote them, which led to four small fixes. Together with a full scan that did not finish, it found 13 problems, 1 of medium and 12 of low severity. All have a fix. Of one, the short time between checking and opening a file, a small part remains, as listed under the known problems.

This is not a full scan. Still to do:

- A full scan that runs to its end
- A second, independent check of the findings
- Trying attacks on the running app. So far the code was read and the unit tests were run.

## Missing

- An app to download. You build it from source, and it is not notarized.
- Mail, and photos in the news
- Ready-made sources for public bodies without a feed that we could find, such as NAV and the Norwegian police
- Chat in Nynorsk, which Apple does not list among the model's languages

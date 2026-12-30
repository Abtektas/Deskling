# Roadmap

What Deskling can do, what is wrong or missing, and what comes next. This page describes version 1.0.5. There are no dates, because none are planned.

## What is there

Tested on one M4 Mac with macOS 27.3, by hand and with 185 automatic tests:

- Chat with Apple's on-device model, with saved conversations and 12 ready-made prompts
- Six tools: open an app, find files, open or show a file, read the system status, create a reminder, calculate. Opening a file and creating a reminder wait for your click.
- Morning Brief: a daily front page with events, reminders, official warnings and news from the sources you choose. It is made at its set time, or later the same day when the app was closed at that time.
- In the brief: official warnings for one county or all of Norway, the day in one line, and reminders from today and the last 7 days, with older ones counted
- A window that keeps its size and place after it is closed, after the app is quit and after a new version is installed
- An approval card that leaves the message field in the window. Up to 1.0.3 the message field left it when a card appeared. An automatic test now opens both kinds of card, with a short and a long text, in a real window at three sizes. By hand, both cards were tried in an installed build in full screen and at 620 x 472 points, the smallest size.
- A chat that follows its newest message, also after the window got smaller, and stays where it is while you read further up. Up to 1.0.4 a chat that no longer fitted after the window got smaller stayed at its start, and new replies were out of view. Two automatic tests check this in a real window, and it was tried by hand at the smallest size.
- Opening at login: after a real restart the app opened by itself, and the brief it had missed was ready 12 seconds later.
- The same story from several sources shown once, with the others named under it, and reports of one event in other words put together
- No story again that was in the brief of an earlier day
- A coloured card for each of ten sections, and a page for each with its titles beside their texts
- Norwegian news translated to English on the Mac
- A choice of Nordic news with Norway first, and ready-made sources for it, six of them in English
- NRK's news stays Norwegian unless you choose its translation separately, because NRK asks that its titles and texts are not changed
- An app to download, built by GitHub from the code of the release
- Bigger text for the whole app, in the View menu
- An app icon

## What comes next

In this order. Most of these need a person or another Mac.

| # | Step | Why |
|---|---|---|
| 1 | Test a Mac that is asleep, or off, at the set time | The brief is meant to be ready without opening the app. In the restart test the Mac was on at the set time, and only the app was closed. |
| 2 | Test on macOS 26 and on M1 | Both should work, but the model's context window is only half as large on macOS 26 |
| 3 | A person who tries the app with VoiceOver and with only the keyboard | What VoiceOver is given was read by a program, and what was missing or in the wrong order was corrected. No person has tried it. |
| 4 | Check the notification on screen | The app sends it, but nobody has seen or clicked it yet |
| 5 | A full security scan | Only a light review was done so far, see [Security](#security) |

**Ideas for after 1.0, not decided:**

- Automatic updates
- Notarization by Apple, so that macOS opens the downloaded app without a warning. It needs a paid membership.
- Mail summaries in the brief
- Photos in the news

## Known problems

**Morning Brief**

- Translations can be wrong. Read against the Norwegian, 56 of 70 real items were right in English. In Turkish 43 were, so Turkish is not offered. Typical mistakes are wordplay, compound words and headlines without context. After that count, 18 names and terms that came out wrong were kept from the translation. In 45 other texts with such a term, 23 had it wrong before and none after, but one of them got worse elsewhere.
- News can be in the wrong section. On 180 stories of two days that the rules had not been tuned on, 156 were in a right section, 10 in a wrong one and 14 in none, as judged by an AI model. With the rules of 1.0.2 it was 145, 11 and 24. One rule was corrected after that count, and it was not repeated on other stories. An earlier count for 1.0.2, on other days, had 132, 8 and 4 of 144. A story can fit two sections, and either counted as right. The days were from Christmas week.
- The same story can appear more than once in the lists. On two days of news that the changes in 1.0.3 were not tuned on, 277 stories with 51 repeats, 46 repeats were put under another report and 5 stayed, and no story was put under a wrong one, as judged by an AI model. With the rules of 1.0.2 it was 43. On two earlier days, 404 stories with 67 repeats, 1.0.2 found 53 and put 2 stories under the wrong one. In sport, a rare name in two titles within 12 hours is enough, so two different stories about one athlete can be put together. Short titles without a text, and a Norwegian report next to an English one that is not translated, are missed most. The first screen also leaves out a story whose title shares two words with one that is already there, or that a third title links to it. Two reports with quite different titles can still both be shown.
- A story of an earlier day comes again when another source tells it in quite different words, because only the same article or nearly the same words count. A page that keeps its address and gets new contents every day is left out after the first day.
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

- The model does not always use the calculator, and is weak at arithmetic without it: 29 of 36 answers were right, and 15 of 36 before there was a calculator. [More results](README.md#what-the-model-is-good-and-bad-at)
- The model sometimes copies a very long file path incompletely. The app then looks for the file name in the last list of files, and shows the real path before it opens anything. If two files in the list have that name, or none, the file is reported as not found.
- A file is checked just before it opens. A program that already runs on the Mac could still swap it in the short time between.

**Accessibility**

- With bigger text, buttons, menus and the switches in the settings can keep the size that macOS gives them.

## Not tested

Besides steps 1 to 4 above:

- The note that the app is waiting for macOS while a real permission dialog is open. Its timing has an automatic test, its look does not.
- The download of the translation languages
- The downloaded app on another Mac. Here a test copy with the same signature was blocked at first, as expected. "Open Anyway", and the permissions of the downloaded app, still need a person to click. Opening at login could be turned on with such a signature in a small test program.
- Opening the ready-made prompts from the menu next to the message field
- The new page of the brief in the real window: clicks, keyboard and VoiceOver. So far it was only drawn off-screen, light and dark, wide and narrow.
- The setting for the county of the official warnings, clicked by hand
- The setting "News about", the cards and the pages of the sections in the real window, with the arrow keys. They were drawn off-screen with real news, light and dark, in three widths and with bigger text.
- Nordic news on a normal weekday with every source. The news was from Christmas week, and three large sources were missing from the one weekday that was tried.
- Leaving full screen while an approval card is open, and bigger text with a card in the real window. Full screen was tried before the change to the scrolling in 1.0.5, and not after it.
- The look of the app icon in Finder and the Dock
- "Make Text Bigger" clicked by hand. The brief, the chat and a confirmation were drawn off-screen with the largest text.

## Security

A light review is done. All of the app's code was read once, by an AI model, including the last fixes of 0.1.1. The changes in 0.2.0, 0.3.0, 1.0.0, 1.0.1, 1.0.2, 1.0.3, 1.0.4 and 1.0.5 had only a short review by the AI model that wrote them. The one of 0.2.0 led to four small fixes, and the later ones found nothing new. Together with a full scan that did not finish, it found 13 problems, 1 of medium and 12 of low severity. All have a fix. Of one, the short time between checking and opening a file, a small part remains, as listed under the known problems.

This is not a full scan. Still to do:

- A full scan that runs to its end
- A second, independent check of the findings
- Trying attacks on the running app. So far the code was read, and the unit tests give hostile feeds, tool arguments and calculations to the running code.

## Missing

- Notarization of the app to download, and automatic updates
- Mail, and photos in the news
- Ready-made sources for public bodies without a feed that we could find, such as NAV and the Norwegian police
- Chat in Nynorsk, which Apple does not list among the model's languages

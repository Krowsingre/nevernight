# The Chronicles of Everlight: Requirements Draft

Dec 24, 2026 · Krowsingre Publishing

## How to read this

This draft records every game rule decided so far, for review before the app skeleton is built. Each rule here was stated by the author or the owner. Anything not yet decided is listed under **Still open**, and nothing in this draft fills a gap by assumption.

Where an answer could be read two ways, the draft says which reading it uses and lists it under Still open to confirm.

## What the app is

The Chronicles of Everlight is a year-long Christian fantasy journaling game, delivered as an app. Each day the player reads a written prompt and writes part of their own story in an in-app journal. The story is slice of life, but it builds toward one overall mystery: the history of a place, the people tied to it, and something they have lost over the generations. By the end of the year the player has restored what was lost.

- **The player is the author.** The prompts are written in advance; the player writes the story and decides how it turns out.
- **The card used for an entry appears next to that entry** in the journal, automatically.
- **Inspirations:** One Card a Night (the original reference video), Folklore Forest and The Advent Inn. Their structure is borrowed; their writing, characters and art are not.

* **Setting:** an epic Christian fantasy world, in the spirit of Narnia or Middle-earth, with a down-to-earth, slice-of-life story set inside it.
* **Devices:** iPhone and iPad to start.
* **Writing:** the author writes the prompts, events, leads and endings.

## The year

The year begins on the day the player starts and runs for 366 days of the game’s own calendar.

**Two clocks**

- **World calendar:** internal to the story. Its date moves forward every real day, whether or not the player plays. Only Rewind Time moves it back. The calendar view combines a Stardew Valley style calendar with app-style day counting.
- **Play counter:** counts the days the player has actually played.

**Seasons** follow the fictional game calendar. Missing a day does not delay them, because the world calendar keeps moving. Using Rewind Time shifts the game calendar relative to the real one. A 366-day game year also drifts one day against a 365-day real year, so the game's seasons only roughly match the real ones.

**Missed and make-up days**

- A day the player doesn’t play is missed. Game time keeps passing whether or not they play.
- Any missed day can be made up later, and making up is optional.
- Days made up on or before Day 366 count toward the ending and the completion percentage. Days made up after Day 366 count toward the completion percentage only.
- A missed day that is never made up is lost, including its prompt.
- There is one mode only. Players cannot switch between rule sets.

**Rewind Time button** (working name)

- Usable up to 6 times per playthrough. One use covers every missed day.
- The app tells the player how many days they are missing and asks them to confirm.
- After confirming, the game calendar shifts back to the **first** missed day, and the player continues from there as though they never missed a day. Nothing is skipped: every prompt, event and lead stays in place.
- Days the player completed or made up after that first missed day come around again. For each, the player can keep what they wrote before or rewrite it.
- The player’s year finishes later in real time by the number of days rewound.
- It works like the catch-up option in Bible app devotional plans.

*Example:* Days 4 and 6 are completed and Day 5 is missed. On Day 7 the player rewinds: the app reports 1 missing day, then returns them to Day 5. When they reach Day 6, they keep or rewrite their earlier entry.

**Calendar view**

- Shows upcoming special days (events, leads, holidays) ahead of time.
- Shows which days the player missed.

**Streak**

- The app shows a streak of consecutive days played.
- Making up a missed day does **not** count toward the streak.
- There are streak rewards. What they are is not decided yet.

## Daily journal entries

Most days are ordinary journal days: the player gets a prompt and writes an entry.

- **Prompts are cards** describing people, scenarios, places or events. The player writes the story based on the card.
- **Six prompts a day**, for now. This number may change.
- **The card’s art is placed next to the entry** in the journal automatically. There is no shuffling or cutting by hand; the app handles all physical steps.
- On a special day (an event, lead or holiday), the special **replaces** that day’s journal entry.

How the daily prompts are organized is not decided yet. The two options under consideration:

| Option | How it works | Daily prompts to write |
| --- | --- | --- |
| Unique prompts per day | Each day has its own six prompts, like The Advent Inn | about 1,960 |
| Seasonal decks | One deck per season; draw three cards, pick one, the other two go back; some cards unlock only after the story introduces what they mention | about 360 |

In the deck option, the plot stays consistent between players because it lives in the events, leads and holidays, not in the daily cards.

## Special days

Three kinds of special day replace the normal journal entry. All are required parts of the year, and a missed special day can be made up like any other day.

| Special | How often | What it is | Count per year |
| --- | --- | --- | --- |
| Event | Every two weeks | A story event. Appears to be a separate story, but ties into the main story and mystery | 26 |
| Lead | Every month | A piece of the core mystery (see next section) | 12 |
| Holiday adventure | On the holiday’s date in the game calendar | Christmas and Easter adventures | 2 |

No two specials ever share a day. All 40 special days are set in one fixed schedule; when two would land on the same date, one moves to a nearby day. That leaves 326 ordinary journal days in the 366-day year.

Events, leads and holiday adventures all fall on fixed dates of the **game calendar**, the same for every player. A missed special can be made up like any other day, or recovered with the Rewind Time button.

## The mystery and the restoration

Twelve leads, collected one a month, restore what was lost. The final lead completes the restoration. There is no guessing: the mystery is solved only through the leads.

**Each lead does two things**

- **A piece of history:** it uncovers part of the story of the place, its people and what they lost.
- **A piece of the picture:** it visibly restores one part of what was lost, so the player watches the restoration build across the year.

**How a lead is unlocked**

1. Leads arrive in a fixed order, the same for every player.
2. On a lead day, the player draws a prompt card from one shared lead deck of 15 cards.
3. The card sets how the character comes across the lead: discovering it, working it out, being told by a character and so on.
4. The player writes the entry. Writing it unlocks the lead. Leads are never simply handed out.

Each lead’s piece of history is fixed; the card only frames how the player meets it. With 12 leads drawn from 15 cards, 3 cards go unused in each playthrough.

**At the final lead**

- If any leads are missing, the restoration is incomplete.
- The app reminds the player which leads they missed.
- A player who chooses to make one up gets a prompt for that missed day; finishing it unlocks the lead.
- The player then writes the story of their character completing the restoration and what it means.

## Endings

The game has five endings. Two things decide which one the player reaches: whether the restoration is complete (all 12 leads) and what share of the year’s days they completed.

| Restoration | Days completed | Ending | Canon? |
| --- | --- | --- | --- |
| Complete | 100% | Special ending: the true ending plus something extra | Yes |
| Complete | 90–99% | True ending | Yes |
| Complete | under 90% | Non-canon ending A | No |
| Incomplete | 90–100% | Non-canon ending B | No |
| Incomplete | under 90% | Non-canon ending C | No |

- On a 366-day year, 90% is 330 days (329.4, rounded up), so a player can miss up to 36 days and still reach the true ending.
- Only days completed on or before Day 366 count toward the ending, including made-up days. Days made up after Day 366 still raise the completion percentage.
- There is one true ending. The special ending is that true ending with an addition.
- The progress tracker is this pair of counts (leads found and days completed). The Advent Inn’s prompt-symbol tracker is not used.

## Content to be written

The rules above set how much writing the year needs. The author writes the prompts, events, leads and endings. Who creates the illustrations is not decided.

| Content | Amount |
| --- | --- |
| Daily prompts | about 1,960 (unique per day) or about 360 (seasonal decks) |
| Biweekly events | 26 |
| Leads: piece of history and picture piece each | 12 |
| Shared lead prompt cards | 15 |
| Holiday adventures | 2 (Christmas, Easter) |
| Endings | 5 |
| Card art | one image per prompt card, plus event, lead and holiday art |
| Restoration picture | one image in 12 revealable pieces |

## Technical decisions

- **Devices:** iPhone and iPad.
- **Journal input:** typing and Apple Pencil handwriting.
- **Sync:** a player’s journal is the same on every device signed in to the same Apple ID.
- **Game calendar:** fictional months, 366 days in total.
- **Day boundary:** a day ends at midnight in the player’s time zone, for missed days and streaks.
- **Code:** the Krowsingre/nevernight repository.

## Still open

**Rules to confirm**

- [ ] **Rewind Time’s final name.**
- [ ] **Easter’s date.** Easter moves every real year, so the game calendar needs one fixed in-game date for it.
- [ ] **Daily prompts:** unique per day, or seasonal decks?
- [ ] **Streak rewards:** what they are.

**From the original proposal, not yet decided**

- [ ] **Who the player is:** a character in the village, the Keeper of the Journal, or a traveller pulled into another world.
- [ ] **The map:** a picture to look at, a map that fills in as places appear, or one players tap.
- [ ] **Letters, seals and artifacts:** added to pages automatically, placed by the player, or something else.
- [ ] **Recurring characters:** the story has characters who can tell the player things; is there a set cast?
- [ ] **Who creates the illustrations.**
- [ ] **Who checks the Christian and biblical content.**

**Technical questions for later** (raised by the developer, not the proposal)

- [ ] The fictional months’ names and lengths, adding up to 366 days.
- [ ] The development setup for building iPhone and iPad apps from Windows.

## Not part of this app

These were considered and left out, or were never part of the proposal:

- **AI-written story or AI responses to journal entries.** The player is the author; written prompts keep the theology and tone reviewable.
- **Guessing the mystery.** It is solved only through the leads.
- **Switching modes** between missed-day rules.
- **The Advent Inn’s Warmth / Secrets / Gifts symbol tracker.** Endings come from leads and days completed instead.
- **Branching dialogue, character stats, combat or free-roaming exploration.**

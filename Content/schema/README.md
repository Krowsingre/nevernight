# Content: the author's spreadsheet

The author writes the story in one spreadsheet with eight sheets. Each sheet is saved as a CSV file (UTF-8) in the `content/` folder of the private repository `Krowsingre/nevernight-archive`. Art goes in its `art/` folder. Nothing in this public repository contains the story (DECISIONS O3).

The first row of every sheet holds the column names below. The columns can be in any order. Blank rows are ignored.

| Sheet (file) | Columns | What a row is |
| --- | --- | --- |
| `pack.csv` | key, value | Two rows: `id` (a short name for the pack) and `version` (a whole number; raise it with every change) |
| `calendar.csv` | month, length, season | One row per fictional month, in calendar order. The lengths must add up to 366 |
| `cards.csv` | id, season, category, text, art, unlock_day | One nightly card. `season` must match a season in the calendar. `category` is free text, such as person, place or scenario. `unlock_day` (optional) is the first game day the card may be dealt, for cards that mention something that happens later |
| `events.csv` | id, day, text, art | One of the 26 biweekly events, on its game day |
| `leads.csv` | number, day, id, text, picture_art | One of the 12 monthly leads: its number (1 to 12, in calendar order), game day, the piece of history the entry unlocks, and its restoration picture piece |
| `lead_cards.csv` | id, text, art | The 15 lead cards. Each playthrough uses 12 and leaves 3 unused |
| `holidays.csv` | id, name, month, day, text, art | Easter and Christmas, on a fictional month (counting from 1) and day |
| `writing.csv` | id, kind, text, art | Six rows, one of each kind: `restoration`, `ending_true`, `ending_special`, `ending_a`, `ending_b`, `ending_c` |

Every `id` must be unique across the whole pack. `art` is a file name inside `art/`.

## The checks

`everlight-content build content/ pack.json` turns the sheets into the app's content pack and checks it:

- 366 days across the months, and one lead in each month
- no two special days (event, lead, holiday) on the same game day
- each season has enough cards for one a night, counting unlock days
- unique IDs, and no empty text

Problems are reported by file, row and column, never by quoting the text, so the build logs stay safe to read in public. The release build also refuses anything marked `PLACEHOLDER`.

`everlight-content template <folder>` writes a complete set of placeholder sheets. They are the easiest starting point for the real spreadsheet.

# The Chronicles of Everlight · Design III

Tentatively approved for design review, December 25, 2026. Krowsingre Publishing.

Download [Everlight-III.html](Everlight-III.html) and open it in a browser. It is self-contained. Use sample writing only. The preview stores data in the current browser and has no iCloud connection.

## Production rule

**“Advance one day” is exclusively a demo control. Never ship it in the game.** Keep the entire preview outside the app target. Do not port the manual clock, sample reset, simulated conflicts or sample content into player settings. Production progression follows the local midnight boundary. Future prompts remain locked. Make-up and Rewind Time follow the game rules. Test date changes with an injected test clock only.

Verify a release build has no advance control, shortcut, deep link or accessibility action. Check that reopening before midnight keeps the current day, crossing midnight advances it once, and a make-up entry does not advance it.

## Implementation notes

- Keep Today, Journal, Calendar and Restoration in that order. Use bottom tabs on compact screens and a sidebar on wide screens.
- Today prioritizes the prompt and writing action. The illustration, upcoming dates and progress provide context. Use the inline SVG and CSS in the HTML for artwork and styling.
- Pair the prompt with the editor on iPad. Focus hides the prompt. Preserve typed and drawn blocks, distinguish draft storage from completion, and save revisions without overwriting prior writing.
- Show the rewind destination, days added, revised end date and uses remaining before confirmation. Preserve earlier entries for replay.
- Treat the three sample cards, dates, lead placements and mock conflict as examples. Follow the repository decisions and state and sync specifications for gameplay. Browser canvas and local storage only demonstrate interactions. Use native handwriting and persistence for the app.
- Review both device sizes with large text, VoiceOver, the keyboard visible and long prompts. The original mockups remain one folder above.

## Screens

![iPhone Today](Everlight-iPhone.png)

![iPad Today](Everlight-Today.png)

![iPad writing workspace](Everlight-iPad.png)

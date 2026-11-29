# Pride: the desktop facelift

Status: approved by the owner on 2026-11-29. It was designed in conversation from stub screenshots of every page, then from
mockups the owner compared at both of their window sizes. It builds on part 1
(`2026-11-05-training-design.md`). §6 and §7 of that spec still hold except where this one says otherwise.

The facelift gives every page of the desktop app a layout that uses the window. Pictures get big enough to tell exercises
apart, and each page shows clearly what matters most. In the owner's words, the app today feels like "I just need a
container to put this button in". After the facelift it should feel clean, clear and easy to use.

## Why

From the screenshots (1600 × 1000, stub data):

- **The top bar wastes space.** It holds only a 520px search field, and every page loses about 90px before its title.
- **Widths don't fit the window.** Today stretches to 1480px, which leaves about 900px of empty row between an exercise and
  its suggestion. Programs, the routine editor and Settings sit in fixed 640–880px columns against the left edge, and
  the right half of the window is empty.
- **The pictures are too small to tell exercises apart.** They are 56px on Today and in Log a workout, and 48px in the
  routine editor and its picker.
- **Nothing guides the eye.** Body text, labels and buttons are all about 13px, every button is the same dark pill, and
  a red Delete/Remove box repeats on every row.
- **The rail misleads.** Its icons have no labels, and Settings sits with the four places the person goes to.
- **Building a routine is hard.**
  - The add-exercise picker is a 640px list of small rows.
  - A person who skips the intro has no equipment saved, so the picker quietly hides everything that needs equipment.
- **Some empty places are blank.** Empty Today shows one line and seven blank day boxes; a free workout shows one line
  and an empty page.

The owner uses Pride at two sizes:

- a 17" laptop, about 1280px wide;
- maximised on a 27" monitor, about 2560px wide.

Every layout below is specified for both.

## Decisions

| Topic | Decision |
|---|---|
| Scope | How the desktop app looks and is laid out, plus one behaviour change: all equipment on by default. No new features, and no server routes or rules change except the equipment default. |
| Kept from part 1 | The Superbia colour tokens; Cinzel headings and Segoe UI body text; gold only for crowns and suggestions; every word in `words.mjs` and the banned list; the voice; the pages and how they connect. |
| Top bar | Removed from every page. Search lives only in the Catalog and in the routine editor's add panel. Ctrl+K is dropped. |
| Rail | Each icon gets a label. Today, Programs, Catalog and Progress sit at the top; Settings, a divider and Sign out sit at the foot. |
| Wide windows | One size step: at a window width of 1900px or more, all sizes grow by 30%. |
| Today | Layout B, "Throne + side". It replaces T1. |
| Routine editor | Layout R1, "Picker beside": the add panel is always open beside the routine. |
| Log a workout | L2 cards stay, with bigger pictures and set chips. |
| Other pages | Each gets the one proposal the owner approved (sections below). |
| Equipment | Everything is on by default; the person turns off what they don't have. |
| Crowns | Always the app's own `app/assets/images/crown.svg`, always gold. |
| Kept out | Per-set weight targets and routines on set weekdays, which go to one routine-planning spec of their own. Ctrl+K. |

## 1. The frame

**The shell (`NavShell.qml`).**
- **The top bar and `QuickSearch` go.** Each page now starts at the top with its own title.
- **The banner** saying Pride can't be reached moves to the top of the page area, above the page's title.

**The rail.**
- **Size and items.** The rail is 84px wide (it is 68px today). Each item is an icon with its label beneath in caption size.
- **The current page** has the `accentSubtle` fill, with its icon in `accentColor`.
- **Order, top to bottom:**
  1. the crown icon;
  2. Today, Programs, Catalog, Progress;
  3. a gap that fills the space;
  4. Settings;
  5. a short divider;
  6. Sign out.

**Content width.**
- Page content is capped at 1760px and centred in the space beside the rail.
- The side margins are `spacingLarge × 2` (48px at base size).
- The Catalog's grid is the one exception (§3, Catalog).

**The size step.**
- **The multiplier.** `Preferences` gains `sizeScale`. It is 1.0 below a window width of 1900px and 1.3 at 1900px or more.
- **What it scales.** Every font size, spacing, radius, picture size and fixed column width goes through it.
- **Code.** Pages read the scaled values from `Preferences`, never raw numbers. Base sizes stay the resettable look
  tokens.
- **The effect.** On a 27" screen the extra width makes things bigger and clearer, not just wider. The laptop stays at
  base size.
- **The 1.3 factor** is a constant, not a setting.

## 2. Type, controls and motion

**Type scale.** Base sizes, before the size step:

| Role | Face | Size |
|---|---|---|
| Page title | Cinzel | 44px (`fontSizeDisplay`, today 26) |
| Card and routine names, result card, section titles inside cards | Cinzel | 18–26px |
| Exercise name on a card | Segoe UI semibold | 16px |
| Targets ("3 × 8–12") | Segoe UI semibold, tabular numbers | 20px |
| Body, buttons | Segoe UI | 14–15px |
| Eyebrows ("NEXT UP", "THIS WEEK") | Segoe UI, capitals, letter-spaced | 11px |
| Muted metadata ("Last time …") | Segoe UI, `textMuted` | 13px |

**Buttons.** There are three kinds:
- **Main:** one per page at most, with a gradient from `accentDeep` to `accentColor`. It is used for Log this workout, Save
  workout, Add to a routine…, Sign in and Done.
- **Quiet:** a plain or transparent `backgroundTertiary` button for everything else.
- **Gold-outlined:** for suggestion actions only (Take it).

**Destroying things is quiet.**
- Delete and Remove become a muted × on the row, or an item in a ⋯ menu.
- `dangerColor` appears only inside the confirmation dialog and on "Sign it out" for another device.

**Cards.** These keep their meanings:
- a border and fill mark something you can act on;
- a gold border marks a card that holds an open suggestion;
- the `accentColor` border marks the current or next-up item.

**Crowns** use `crown.svg` through `TintedIcon` in `goldColor`, everywhere a crown shows.

**Motion.** Everything takes 200ms or less, eases out, and never repeats on its own:
- **Changing page:** the new page fades in and slides up by 8px.
- **Hovering a card:** the card lifts slightly (a 2px offset and a stronger border).
- **The result card:** it scales in from 96%, with its crown fading in first.
- **Changing a set chip:** the chip flashes briefly in `accentSubtle`.

## 3. The pages

### Today: layout B, "Throne + side"

**Two columns:**
- the main column, which fills the remaining width;
- a side column of 360px (base).

**The main column:**
- **The heading block:**
  - the eyebrow "Next up";
  - the routine name in Cinzel at page-title size;
  - the line "planned for tomorrow · 6 exercises · 18 sets".
- **One wide card per exercise:**
  - the picture fills the card's left side at 220px wide (base, 3:2);
  - on the right are the name, the target, and "Last time …".
- **The suggestion sits at the card's foot.** It is the gold chip with Take it and Not yet, or the stall line with Noted.
  A card with an open suggestion has the gold border.
- **Columns:** one column of cards on the laptop, two once the main column is wider than about 1100px (base).

**The side column stays in view while the main column scrolls:**
- **Log this workout,** as the page's main button at full column width.
- **A "This week" panel:**
  - the seven days as a short list, one row per day;
  - each row shows the weekday with its state on the right ("Done" in `accentColor`, "Today" on today's row).
  - Nothing marks a day as missed.
- **A "Recent crowns" panel:** each crown on its own line, with the gold crown, the record, and the exercise and day.

**With no program:**
- The card offers two large choices side by side: Show me the introduction, and Start an empty program.
- Log a workout is a quiet button beneath them.
- The week panel still shows, so the page isn't bare.

### Programs

**Two columns:**
- the program list on the left (300px base);
- the open program on the right.

**The program list:**
- **One card per program:** the name, with "2 routines · Mon, Tue, Thu, Fri".
- **The active program** has the `accentColor` border and an "Active" pill.
- **"+ New program"** is a dashed card at the end of the list. It asks for the name after it is clicked, instead of a
  bare name field above the button.

**The open program:**
- **The heading block:**
  - the program name in Cinzel at page-title size, with a pencil to rename it (in place);
  - the line "2 routines, in rotation · Next up: Lower";
  - Duplicate as a quiet button;
  - a ⋯ menu holding Follow this one (`followThis`, when it isn't the active program) and Delete.
- **Planned days:** seven larger day chips (52px wide, base), with the existing hint line under them.
- **"Routines, in rotation":**
  - **A grid of routine cards:** 2 across on the laptop, 3 on the 27".
  - **Each card** has a mosaic of its first six exercise pictures (3 × 2) on top, then the name in Cinzel,
    "6 exercises · 18 sets", and the drag handle.
  - **The next-up routine** has the `accentColor` border and a "Next up" pill.
  - **Delete** for a routine moves into its editor.
  - **"+ Add routine"** is a dashed card at the end of the grid.
- **Room for routine planning.** A routine card can later show its weekdays; the routine-planning spec decides that.

### Routine editor: layout R1, "Picker beside"

**Two columns:**
- the routine on the left;
- the add panel on the right (400px on the laptop, 460px base on the 27"; the size step scales both).

**The routine column:**
- **The heading:**
  - "‹ Upper/Lower" as the way back;
  - the routine name in Cinzel at page-title size, with a pencil to rename it;
  - the line "6 exercises · 18 sets";
  - a ⋯ menu holding Delete (with the existing confirmation).
- **One card per item,** left to right:
  - the drag handle;
  - the picture (168px wide base, 3:2);
  - the name, with one row of labelled fields under it: Sets, Reps (from–to, or Time, or Distance and time, by the
    exercise's measure), Weight with its unit, Rest;
  - a muted × at the top right to remove the item.
- **The note** reads "+ Add a note" until written, then shows the note.
- **Unit choice.** The two lb/kg chips on every row become one small unit label beside the weight. Clicking it switches
  between lb and kg. It stores the same `targetUnit` as today.

**The add panel stays open:**
- **Its contents:**
  - the title "Add exercises" (Cinzel);
  - a search field;
  - a row of muscle chips;
  - an equipment switch: "Mine" (the default) or "Everything";
  - a two-column grid of picture tiles.
- **Each tile** shows the picture, the name and the equipment, with a + in its corner.
- **Adding:**
  - Clicking a tile adds the exercise to the end of the routine.
  - The tile's + becomes ✓, and its equipment line becomes "In this routine".
  - The routine column scrolls to show the new card.
- **The existing `pickerNothing` words** stay for the case where nothing fits the person's equipment.
- **`ExercisePicker.qml`** stops being a 640 × 600 dialog and becomes this panel.

### Catalog

- **The filter panel stays as it is.**
- **Tiles:**
  - Tiles fill the row: as many columns as fit at a minimum tile width, **at most 6**, and every tile grows to share the
    leftover width equally.
  - `tileWidth` becomes that minimum width, default 240 at base size.
  - This gives about 3–4 columns on the laptop and 6 at about 330px each on a maximised 27".
  - Pictures keep 4:3.
- **"Add my own exercise" and "Narrow by name"** stay in the page's own heading row.
- **The content cap doesn't apply here.** The grid uses the full width beside the filter panel, and the 6-column cap keeps
  tiles large.

### Exercise

**Two columns, about 55 : 45:**
- the pictures on the left;
- the facts on the right.

**The pictures:**
- The picture fills its 3:2 frame with no dark bands.
- Under it, real thumbnails (120px base) switch pictures, replacing the "1 of 2 / 2 of 2" chips.
- The current thumbnail has the `accentColor` border.

**The facts:**
- **Name and summary:**
  - the name in Cinzel at page-title size;
  - the level, measure and region as chips.
- **Add to a routine…** is the page's main button.
- **Muscles and equipment as chips:**
  - "Works": the main muscle, filled with `accentSubtle`;
  - "Also works";
  - "Equipment".
- **"Your records":**
  - the person's records with gold crowns;
  - when there are none, a dashed empty-state card with `noHistoryYet`.

**Below both columns:**
- **"How it's done":** the steps as a numbered list, with numbers in small filled circles, at a readable width (about
  900px base).
- **The source's credit** stays last.

### Log a workout

**The heading:**
- The title, then two labelled controls side by side:
  - **Date:** "‹ Today · Sun 29 Nov ›";
  - **Routine:** "Next up: Lower ▾", opening the list of routines and Free workout.
- The existing hint line sits under them, not floating to their right.

**The cards (L2, kept):**
- **Columns:** 2 on the laptop, 3 on the 27".
- **Each card:**
  - a 132px (base) picture on the left;
  - the name in Cinzel and the target;
  - the gold "Suggested next" chip where there is one;
  - the set chips, which are bigger (15px numbers, more padding);
  - "+" to add a set and × to remove the exercise.
- **The rest is unchanged:** editing a chip in place, warm-ups, and the sticky footer with the count, Cancel and Save
  workout.
- **"+ Add exercise"** also appears as a dashed card after the last card.

**A free workout:**
- The empty page shows a large dashed area with the existing `logEmpty` words ("A free workout. Add the exercises you
  did.").
- Clicking the area opens the picker.

**The result card** gets bigger (620px base):
1. the gold crown icon, large;
2. "Logged" in Cinzel at 40px, with the summary line;
3. each new crown and each new suggestion on its own gold-edged line, with the exercise's picture;
4. at the foot, "Next up" with the routine name in Cinzel and a strip of its first five pictures, and Done as the main
   button.

### Progress

**Two columns:**
- the exercise list on the left (320px base);
- the main area on the right.

**The exercise list:** each row gains a 60px picture beside the name and its best line. The selected row has the
`accentSubtle` fill.

**The main area:**
- **The chart card:**
  - the exercise name in Cinzel;
  - the measure chips (Best set, Estimated 1-rep max, Volume);
  - the chart, which gains a value axis with gridlines, date labels and a soft `accentColor` fill under the line;
  - gold points mark crowns, as today;
  - the Records with gold crowns.
- **Under the chart card,** two cards side by side:
  - **Workouts per week:** a bar chart with the count above each bar and the week under it;
  - **History:** newest first, so the history is on screen without scrolling.

**With nothing logged:** the page says what will appear here and offers Log a workout.

### Settings

**Layout:**
- Grouped cards side by side, 2 across on the laptop and 3 on the 27", instead of one long column.
- Inside a card, each setting is one row: the label on the left, the control on the right, and any hint under the label.

**The cards:**
- **Training:**
  - Units (lb | kg);
  - Step-ups (upper and lower fields, with the existing hint);
  - Goal;
  - Days a week;
  - Week starts on;
  - Show the introduction again.
  - Each choice is a segmented control on one line.
- **Your equipment:**
  - every piece as a row with a switch, in two columns;
  - all switches on by default (§4);
  - one line saying everything is on until the person turns off what they don't have.
- **Account:**
  - Signed in as …;
  - Devices that sign in by themselves, where this device reads "This device" with its short id muted beneath, and other
    devices show their id and last sign-in, with "Sign it out" as a quiet red button;
  - Sign out stays in the rail.
- **Look:** the look tokens, with Reset the look.

### Sign-in and Intro

**A split screen:**
- **Left (about 55%):** a deep violet ground (a radial glow from `#3A1F7A` into `backgroundPrimary`), a large faint crown,
  "Pride" in Cinzel at about 88px, and the line "Where do you stand?".
- **Right:** the form on `backgroundPrimary`, 360px wide, with the title "Sign in" in Cinzel. The fields, the sign-up key
  box and Sign in are kept as they are.

**The Intro** uses the same split. The left side keeps the crown and the step's title. The right side holds the step,
with Next and Skip at its foot. The steps and their words are unchanged.

## 4. The behaviour change: all equipment on by default

**Today.** A new account has no rows in `UserEquipment` until the intro's equipment step is answered. Skipping the intro
leaves it empty, and `Catalog::pick` then shows only bodyweight exercises.

**After the facelift:**
- **New accounts:** the server gives every new account every piece of equipment in `catalog.EQUIPMENT` when it creates
  the account.
- **Existing accounts:** once, the server gives every account with no `UserEquipment` rows the full list. This is a
  one-off migration with a test, run with the release.
- **Unchanged:**
  - the intro's presets still replace the list;
  - Settings' switches still turn single pieces off and on;
  - the routine picker's "Mine / Everything" switch still works as now.
- **No route changes shape.** This is the facelift's only server change.

## 5. Words

- Every existing word in `app/qml/logic/words.mjs` is kept.
- The facelift adds a few. Each new one goes into `words.mjs` and passes the banned-word tests in
  `app/tests/qml/tst_words.qml`:
  - "Add exercises" (the panel title);
  - "In this routine";
  - "+ Add a note";
  - "Next up" as a pill;
  - the equipment card's line;
  - the empty-state lines for Today, Progress and a free workout;
  - "Another device" if Settings needs a name for a device that isn't this one.
- **Reused, not new:**
  - the rail labels (`navToday`, `navPrograms`, `navCatalog`, `navProgress`, `navSettings`, `signOut`);
  - Follow this one (`followThis`);
  - the free-workout line (`logEmpty`);
  - the routine heading's summary line, which uses `logSummary`'s wording.
- The voice is unchanged: proud with a wink, never shaming, and nothing missed, late or behind.

## 6. Testing

- **Screenshots of every page** with `app/tests/stub/grab.ps1`, at both sizes: `-Size 1280x800` and `-Size 2560x1440`.
  The owner compares them with the approved mockups.
  - **Today:** with and without a program.
  - **Log a workout:** from the Lower routine, the result card, and a free workout.
  - **Exercise:** with pictures and without.
  - **The rest:** the Routine editor, Programs, Catalog, Progress, Settings, Sign-in and the Intro.
- **Unit tests:**
  - `tst_pages` keeps passing.
  - New checks cover the size step (1.0 below 1900px, 1.3 at or above), the Catalog column count (never more than 6,
    and tiles fill the row) and the rail order.
- **Server tests:**
  - a new account has every piece of equipment;
  - the one-off migration fills only accounts that had none.
- **Wording:** `tst_words` passes with the new words.
- **Before any push:** `powershell -File tools/check-public.ps1` prints clean.

## Done when

- every page above matches its section at 1280 and 2560 wide;
- there is no top bar and no Ctrl+K;
- the rail reads Today, Programs, Catalog, Progress, then Settings and Sign out at the foot;
- a new or equipment-less account sees every exercise in the routine panel until it turns equipment off;
- the colours, fonts, gold rule, words and voice are as part 1 left them, plus §5's additions;
- the tests in §6 pass.

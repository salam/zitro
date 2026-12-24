# Guided tour on the StickS3: design

Status: design, 2026-11-14. Approved by Matthias with one change (two presses of B open the menu). Not built yet.

Builds on: [guided tour](2026-11-08-guided-tour-design.md) and the button UI module (branch `feature/button-ui`, spec `2026-11-14-button-ui-module-design.md`).

## Why

The tour is the first thing a child sees on a new stick. On the StickS3 it doesn't work well today, because the StickS3 has no Button C and `board.h` turns C into a double click on B:

- **▶ (next) is a double click on B.** A single press on the side button, which is what a child tries first, opens the menu.
- **Both come 1 s late.** M5Unified decides single or double click only after the hold threshold (`setHoldThresh(1000)`) has passed since the last click.
- **Tapping fast does nothing.** Three or more quick clicks give no single and no double click, and the setup gesture is blocked during the tour.
- **In the menu, "next row" is a double click too.**

## Goals

- **On the StickS3 the tour needs only two buttons.** One press of B is ▶. Two presses of B open the menu (Matthias, 2026-11-14).
- **▶ comes quickly.** It fires after a short wait of about 0.4 s instead of today's 1 s. The stick needs that wait to tell one press from two.
- **The menu stays reachable on every step.** Nothing ends the tour by accident, as before.
- **The Plus2 tour stays exactly as it is.**
- **The StickS3's front key looks like the real key** on the home screen ("Press [ ] button") and on the tour's first screen ("Drück [ ] und sprich:"): blue, thin, upright, rounded, without a label (Matthias, 2026-11-14). The button UI module draws it (see "Front key").

## Non-goals

- Where tabs sit on the StickS3 and how they look: that's the button UI module.
- The vocabulary trainer and the shop game. They use the same pattern (C answers or goes on) and will face the same question, but not in this work.
- Changing what B and C do outside the tour.

## Anti-goals

- A press that does nothing, or a step that feels stuck.
- A tab that shows something other than what the press does.
- A menu that can't be reached on some step.

## Approaches

Picked: **B**.

- **A. Keep the mapping and let the button UI module's "2×" tab explain it.**
  - For: the tour teaches the gesture that means "next" everywhere else on the StickS3.
  - For: nothing to build beyond the module.
  - Against: every step waits a second, tapping fast does nothing, and a single press opens the menu.
  - Rejected.
- **B. The tour gets its own two-button flow on the StickS3.**
  - For: fast and hard to get wrong.
  - Against: the tour behaves differently from the rest of the StickS3 app, and the docs need a StickS3 version.
  - Picked.

When approving the design, Matthias changed one point: "zwei mal klicken sollte das Menü zeigen". The first draft had a double click as two steps forward, with the menu on holding B only.

## Design

### Change, 2026-11-24: the tour reads B like every menu

The section below describes the tour from 2026-11-14 to 2026-11-16. Matthias then asked to "update to new menu logic" and chose to change the StickS3 only. The tour now reads B as the home menu, the trainer's lists and the shop's menu do (`menuPressRead()`, `home_menu_core.h`). That replaces "once, twice, held" and the 0.4 s wait.

| Step | A (front key) | B click | B held 1 s |
|---|---|---|---|
| Ask | record | menu | menu |
| Retry ("not understood") | record | ▶ to Photo | menu |
| Answer, Photo, Sky, Music | menu | ▶ (the first click skips the quote screen) | menu |
| Grid | menu | next page, after the last: Done | menu |
| Done ("Jetzt du!") | ends the tour, starts a question | menu | menu |
| Menu open | confirms the row | next row, wraps | closes the menu |

- **A click acts at once.** No wait for a second press, so tapping fast through the grid turns pages and never lands in the menu. Two clicks are two steps.
- **Holding is the menu.** Holding opens the menu on every step and closes it when it is open. It is the Plus2's B, as "twice" was.
- **Each click of B is forgotten once read** (`buttonForgetClicks()`, as in the home menu), so M5Unified never decides it as a double or triple click (C or the setup page) after the tour. This replaces the end-of-tour swallow of leftover clicks.
- **B's tab:** where the click and the hold do different things, the 82 px tab has two fields: "1×" and the click's symbol, then a 9 × 3 px bar for holding and its symbol. The steps with a next step show 1× ▶ │ ▬ ⋯, the menu 1× ▼ │ ▬ ✕. Ask and Done show ⋯ alone. The bar is the hold mark of the tab design Matthias picked on 2026-11-22 for all StickS3 screens (variant A, `feature/tab-three-presses`, not merged yet).
- **Built:** `guideS3Button()` takes a `MenuPress`. `guideS3TabBHold()` replaces `guideS3TabBTwice()`. `drawPrintHint()` and `drawButtonHints()` take the hold field's symbol as their optional last argument. `button_press.h` (`stickPressRead()`) and its tests go, because nothing reads presses that way any more. The serial hook is `guidekey o` for a click and `guidekey h` for a hold.
- **The Plus2's tour is unchanged:** B is the menu and C is next.

### Buttons on the StickS3 during the tour (2026-11-14, replaced on 2026-11-24, see above)

| Step | A (front key) | B once | B twice | B held 1 s |
|---|---|---|---|---|
| Ask | record | menu | menu | menu |
| Recording | as today | as today | as today | as today |
| Retry ("not understood") | record | ▶ to Photo | menu | menu |
| Answer, Photo, Sky, Music | menu | ▶ (first skips the quote screen) | menu | menu |
| Grid | menu | next page, after the last: Done | menu | menu |
| Done ("Jetzt du!") | ends the tour, starts a question | menu | menu | menu |
| Menu open | confirms the row | next row, wraps | closes the menu | closes the menu |

- **One rule for each B gesture:**
  - **Once** is ▶ wherever there is a next step. Where there isn't one (Ask, Done), it opens the menu.
  - **Twice** opens the menu on every step, and closes it when it is open.
  - **Holding** does the same as twice, so no press does nothing.
- **Closing the menu:** "Weiter" / "Continue" is preselected. Confirming it with A closes the menu, and so does two presses of B. Two presses of the front key in a row continue harmlessly, as on the Plus2.
- **Tapping fast** (*consequence of "twice is the menu"*): two presses closer together than the wait count as twice and open the menu. A child who taps quickly through the grid lands in the menu, where "Weiter" is preselected. This can't be avoided while two presses mean the menu.
- **The rows stay the same:** Weiter, Ein Schritt zurück (not on Ask), Tour beenden.
- **Unchanged:**
  - Tilting slides the grid pages.
  - Standing the stick upright toggles the Moon picture.
  - A press on a dark screen only wakes the stick. A held B counts as a press here too.
  - The keep-awake rule.

### Tabs on the StickS3 during the tour

- **A's tab:** as on the Plus2. That is the microphone on Ask, Retry and Done, and no tab on the other steps, although A opens the menu there.
- **B's tab** shows what one press does: ▶ (`HINT_LATER`) or ⋯ (`HINT_MENU`).
- **Twice and holding have no tab,** as for double clicks and holds everywhere on the stick. *Changed on 2026-11-16, see below.*
- **No C tab and no "2×" tab in the tour.** *Changed on 2026-11-16, see below.*
- **Menu:** A ✓, B ▼.
- **Change, 2026-11-16 (Matthias at the stick):** "show a one and two press info". Asked where, he chose inside B's tab, "on every screen where 2 presses do something else than 1". B's 82 px tab then shows both halves: "1×" and one press's symbol first (left or top), "2×" and two presses' symbol second, with a thin line between. Twice is the Plus2's B on every step (`guideS3TabBTwice()`): the steps with a next step show 1× ▶ 2× ⋯, the menu 1× ▼ 2× ✕. Ask and Done show ⋯ alone, because once and twice both open the menu. Holding still has no tab.

```
Tabs per screen, StickS3 (the button UI module places them at the real keys):

  Ask          A: mic   B: ⋯
  Retry        A: mic   B: ▶      (B twice: menu)
  Answer…Grid  A: –     B: ▶
  Done         A: mic   B: ⋯
  Menu         A: ✓     B: ▼
```

### How it's built (Claude's calls)

- **The state machine in `guide_core.h` doesn't change.** A new pure function in `guide_core.h` turns a StickS3 press (A, B once, B twice, B held; read by `stickPressRead()` in the new shared header `button_press.h`, which the button UI module will reuse for the whole firmware) into the Plus2 button the state machine already understands, for the current state:
  - B once becomes C where C has a job (forward, or the next row in the menu), otherwise B (the menu).
  - B twice and B held become B. That opens the menu, or closes it when it is open.
  - A stays A.
- **The tabs come from the same function.** B's tab is the hint of the Plus2 button that a B press turns into. So the table above lives in one place, and the tabs can't disagree with the buttons.
- **Host tests** in `tests/guide` check the table, row by row.
- **The tour asks which board it runs on in one place.** A single constant in `guide.ino`, taken from `board.h` (`ZITRO_STICKS3`), is read in two spots: by the press reader in `guideTick()`, and by `guideTabs()`, which every tour screen and the tour's result views go through. No single screen checks the board. This keeps the button UI module's rule that no view needs to know its stick.
- **Reading B on the StickS3 in the tour:**
  - The tour counts B's clicks itself from `M5.BtnB.wasClicked()`, which fires on release. It doesn't use M5Unified's click count, which decides only after the 1 s hold threshold.
  - A second click within the window is "twice", and it acts at once. No second click within the window is "once".
  - The window is a constant of about 400 ms, to be tuned on the stick.
  - `M5.BtnB.wasHold()` fires after 1 s. A release after a hold isn't a click.
- **No new hint kinds.** ▶ is `HINT_LATER`, ⋯ is `HINT_MENU`, ✓ is `HINT_OK`, ▼ is `HINT_NEXT`. None is added to `sketch_jan12a.ino`, because the button UI module moves the `HINT_*` list into `button_ui.h`.
- **Leftover clicks.** M5Unified still counts B's clicks and decides the count 1 s after the last one. If the tour ends inside that second, the next screen could see a single, double or triple click: B, C, or the setup page. When the tour ends, the next second's B click decisions are swallowed. The builder picks how.
- **Serial for tests.** A way to send StickS3 presses through the new function, next to `guidekey a|b|c`, so the tour can be walked on the StickS3 without hands. The name is the builder's call.

### Front key on the StickS3 (button UI module)

Matthias, 2026-11-14: "(M5) Button" becomes "( ) Button", drawn as a thin, upright, rounded blue key.

```
Home screen, StickS3:

┌──────────────────────────────┐
│     🍋 Press ▮ button         │
│       to ask a question      │
│   ↻ Shake for a surprise.    │
└──────────────────────────────┘
```

- **Shape:** about the height of today's key face (about 18 px) and a few pixels wide (about 7 px). Rounded, filled in the blue of the StickS3's key, no label. The exact pixels are the button UI module's call.
- **Where:** `drawFrontKeycap()` in the button UI module draws it. It replaces `drawKeycap(c, "M5", ...)` on the home screen, in the tour, in the vocabulary trainer and in the shop game. This was sent to the session building that module, so this work doesn't touch the key drawing.
- **On the Plus2:** today's "M5" key, unchanged.

## Order

- **This work is based on `origin/main`.** The button UI module has no code yet, and its design waits for Matthias's approval.
- **The tour's StickS3 flow doesn't need the module.** Until the module lands, B's tab sits where the Plus2's B tab sits, which is near the StickS3's B anyway.
- **Once the module's PR exists, this branch is rebased onto it.**
- **Split agreed with the module's session (ai-stick-0a, 2026-11-14):**
  - This work owns the press logic in `guide_core.h` (`guidePress`, `guideMenuPress`, `guideStepForward` / `guideStepBack` and the new press mapping) and which hint kinds `guideTabs()` passes.
  - The module adds an include, '@' in the speak and camera tiles and three functions at the end of `guide_core.h`. It also changes `guide_tiles.ino` (tile text, page dots, counter) and the moon credit in `guide.ino`.
  - Expect a small rebase in `guide_core.h`.

## Docs to update

- `REQUIREMENTS.md`, "Requirements for the Guided Tour":
  - A StickS3 line under "Flow and buttons", with the table above.
  - The Plus2 lines stay.
- `USERGUIDE.md`, "Guided tour": one paragraph for the StickS3. "Press the side button once to go on, twice for the menu."
- `RELEASE_NOTES.md`.

## Testing

- `tests/guide/run.sh`:
  - the new table, plus the tabs derived from it;
  - the click counter (once, twice, a second click just after the window).
- `./verify.sh` builds both boards.
- **On the StickS3, with a hand on the stick:**
  - Walk the whole tour with single presses at a child's pace, and tune the window so that this pace never opens the menu.
  - Press B twice for the menu on Retry, on a grid page and on Done. Then hold B for it.
  - Move through the menu with B, confirm with A, and close it by pressing B twice.
  - End the tour with fast B presses just before it, and check that no setup page opens.
  - Screenshots with `shot`.

## Open checks on the device

- **The motion sensor (BMI270) on the StickS3.** Grid tilting and "Stell mich hochkant!" depend on its axis signs. The button UI module's spec lists this check.
- **Whether a camera module fits the StickS3 at all.** If not, the Camera tile ("M5 3x, with camera module") should go or change on the StickS3. Ask Matthias once this is known.

## Left to the builder

- Names of the new function and of the serial command.
- How the leftover clicks are swallowed.

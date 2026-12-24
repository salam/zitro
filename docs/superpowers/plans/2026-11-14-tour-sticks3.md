# Guided Tour on the StickS3 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On the StickS3, Button B pressed once moves the guided tour on, and pressed twice or held opens its menu. The Plus2 tour stays as it is.

**Architecture:**
- **`button_press.h` is a new pure header.** Its reader turns raw StickS3 button events into "A / B once / B twice / B held". It knows nothing about the tour, because the button UI module and `board.h` will reuse it for the whole firmware (agreed with session ai-stick-0a).
- **`guide_core.h` maps those presses for the tour.** Each one becomes the Plus2 button (A, B or C) that the existing tour state machine already understands.
- **`guide.ino` asks about the board in one place.** One constant decides whether it reads the StickS3 way. `guideTabs()` uses the same mapping, so B's tab shows what one press does.

**Tech Stack:** Arduino C++ (ESP32 / ESP32-S3), M5Unified `Button_Class`, host tests in plain C++17 (`tests/*/run.sh`), `./verify.sh` (builds the Plus2 and the StickS3).

**Spec:** `docs/superpowers/specs/2026-11-14-tour-sticks3-design.md`

## Global Constraints

- **The Plus2 tour doesn't change.** Same presses, same tabs. All existing tests in `tests/guide/test_guide.cpp` keep passing unchanged.
- **The click window is `STICK_TWICE_MS = 400` ms.** A second click counts as "twice" when it comes at most 400 ms after the first. "Once" fires when more than 400 ms have passed.
- **`button_press.h` has no Arduino, M5 or tour includes.** Only `<stdint.h>`. Its names are generic (`StickPress…`, `stickPress…`), because the whole firmware will use it. Session ai-stick-0a has been told these names, so change them only after telling that session.
- **No new `HINT_*` kinds and no edits to the `HINT_*` list in `sketch_jan12a.ino`.** The button UI module moves that list to `button_ui.h`. Use `HINT_LATER` (▶), `HINT_MENU` (⋯), `HINT_OK`, `HINT_NEXT` and `HINT_CANCEL` as they are.
- **Leave the button UI module's parts alone:**
  - `drawKeycap` / `drawFrontKeycap`;
  - `guide_tiles.ino`;
  - the tile texts in `GUIDE_TILES`;
  - the moon credit and `guideDrawMenu`'s look in `guide.ino`;
  - the end of `guide_core.h`. The module appends its functions there, so new tour code goes directly after `guidePress()`.
- **The branch is `feature/tour-sticks3`, based on `origin/main`.** It lands before the button UI module. That module rebases onto it.
- **The repo is public.**
  - No server names, logins or e-mail addresses in code, docs or commit messages.
  - Don't push without Matthias's go-ahead.
- **Commit messages** are plain English sentences in the repo's style. They end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **Before a task with firmware changes is done,** its host tests and `./verify.sh` must pass.

## Review Focus

1. **The tour ends less than 1 s after a B click.** For example: B, B to "Tour beenden", then A. The home screen must not then act on a leftover B click, C click or setup gesture from M5Unified's own click count.
   - Covered in Task 3, Step 4 (reset).
   - Checked on the stick in Task 5, Step 5.
2. **A is pressed while a B click is still waiting** (B, then A within 400 ms). A acts, and the waiting B is dropped. There must be no late ▶ on the screen A just opened.
   - Covered by the test `a_and_hold_drop_waiting_click` (Task 1).
3. **A child taps at about two presses a second (500 ms apart).** Every tap is one step and none opens the menu.
   - Covered by the test `child_pace_is_single_presses` (Task 1).
   - Tuned on the stick in Task 5, Step 3.
4. **The screen is dark and B wakes it.** The waking press only wakes the stick, and it doesn't count towards "twice" either.
   - Covered in Task 3, Step 3 (the input is cleared in the wake branch).
   - Checked in Task 5, Step 4.
5. **A tap in the last 0.4 s of a quote screen.** On Photo, Sky and Music the quote ends by itself after 1.9 s. "Once" only resolves up to 400 ms after the tap, so without a fix the quote would be gone first and the tap would skip the whole view. The quote must wait while a click is still waiting, so the tap skips only the quote, as on the Plus2.
   - Covered by the test `s3_quote_waits_for_waiting_click` (Task 2) and Task 3, Step 3.
   - The quote is the only timer in the tour that changes the step by itself. Grid tilting only moves pages, which is harmless.

---

### Task 1: The shared press reader, `button_press.h`

**Files:**
- Create: `sketch/sketch_jan12a/button_press.h`
- Create: `tests/button_press/run.sh` and `tests/button_press/test_button_press.cpp`. Same layout as `tests/shake/run.sh`, with no font include path.

**Interfaces:**
- Produces:
  - `enum StickPress : uint8_t { STICK_PRESS_NONE, STICK_PRESS_A, STICK_PRESS_B_ONCE, STICK_PRESS_B_TWICE, STICK_PRESS_B_HOLD };`
  - `static const uint32_t STICK_TWICE_MS = 400;`
  - `struct StickPressState { bool waiting; uint32_t clickedAt; };`. The zero value `{false, 0}` means nothing is waiting.
  - `inline StickPress stickPressRead(StickPressState& st, bool clickedA, bool clickedB, bool heldB, uint32_t now);`. Called every loop with that loop's raw events, which are `M5.BtnA.wasClicked()`, `M5.BtnB.wasClicked()` and `M5.BtnB.wasHold()`.
  - `inline bool stickPressWaiting(const StickPressState& st);`. True while a B click waits to become once or twice. Screens with a timer that changes the screen by itself wait while this is true.

- [ ] **Step 1: Write the failing tests** in `tests/button_press/test_button_press.cpp`. Use the `CHECK` macro and `main()` pattern of `tests/shake/test_shake.cpp`, and end with `printf("button_press: %d checks, %d failures\n", …)`.

```cpp
static void once_after_window() {
  StickPressState st = {false, 0};
  CHECK(stickPressRead(st, false, true, false, 1000) == STICK_PRESS_NONE);
  CHECK(stickPressWaiting(st));
  CHECK(stickPressRead(st, false, false, false, 1400) == STICK_PRESS_NONE);  // Exactly 400 ms: still waiting
  CHECK(stickPressRead(st, false, false, false, 1401) == STICK_PRESS_B_ONCE);
  CHECK(!stickPressWaiting(st));
  CHECK(stickPressRead(st, false, false, false, 3000) == STICK_PRESS_NONE);
}

static void twice_at_once() {
  StickPressState st = {false, 0};
  CHECK(stickPressRead(st, false, true, false, 1000) == STICK_PRESS_NONE);
  CHECK(stickPressRead(st, false, true, false, 1300) == STICK_PRESS_B_TWICE);
  CHECK(!stickPressWaiting(st));
  CHECK(stickPressRead(st, false, false, false, 2000) == STICK_PRESS_NONE);
}

static void late_second_click_is_two_onces() {
  StickPressState st = {false, 0};
  stickPressRead(st, false, true, false, 1000);
  CHECK(stickPressRead(st, false, true, false, 1450) == STICK_PRESS_B_ONCE);  // The first, with no loop in between
  CHECK(stickPressRead(st, false, false, false, 1851) == STICK_PRESS_B_ONCE);  // The second
}

static void child_pace_is_single_presses() {
  StickPressState st = {false, 0};
  int once = 0, twice = 0;
  for (uint32_t t = 10000; t <= 12000; t += 20) {
    const bool click = t == 10000 || t == 10500 || t == 11000;
    const StickPress p = stickPressRead(st, false, click, false, t);
    once += p == STICK_PRESS_B_ONCE;
    twice += p == STICK_PRESS_B_TWICE;
  }
  CHECK(once == 3 && twice == 0);
}

static void a_and_hold_drop_waiting_click() {
  StickPressState st = {false, 0};
  stickPressRead(st, false, true, false, 1000);
  CHECK(stickPressRead(st, true, false, false, 1100) == STICK_PRESS_A);
  CHECK(stickPressRead(st, false, false, false, 2000) == STICK_PRESS_NONE);
  stickPressRead(st, false, true, false, 3000);
  CHECK(stickPressRead(st, false, false, true, 3100) == STICK_PRESS_B_HOLD);
  CHECK(stickPressRead(st, false, false, false, 4000) == STICK_PRESS_NONE);
}

static void survives_millis_wrap() {
  StickPressState st = {false, 0};
  stickPressRead(st, false, true, false, UINT32_MAX - 100);
  CHECK(stickPressRead(st, false, true, false, 99) == STICK_PRESS_B_TWICE);  // 200 ms later
  stickPressRead(st, false, true, false, UINT32_MAX - 100);
  CHECK(stickPressRead(st, false, false, false, 250) == STICK_PRESS_NONE);    // 351 ms later
  CHECK(stickPressRead(st, false, false, false, 400) == STICK_PRESS_B_ONCE);  // 501 ms later
}
```

- [ ] **Step 2: Run the tests and check that they fail**

Run: `tests/button_press/run.sh`
Expected: the compile fails, because `button_press.h` doesn't exist.

- [ ] **Step 3: Implement `button_press.h`.**
  - **Header comment:** "Button presses on a stick with two buttons (the StickS3): A, and B once, twice or held. Pure C++, tested on the host: tests/button_press/run.sh". Then `#pragma once` and `#include <stdint.h>`.
  - **`stickPressRead()` rules, in this order.** Time differences are `now - st.clickedAt` in `uint32_t`, so the wrap is safe.
    1. `clickedA`: drop a waiting click and return `STICK_PRESS_A`.
    2. `heldB`: drop a waiting click and return `STICK_PRESS_B_HOLD`.
    3. `clickedB`:
       - with a click waiting at most `STICK_TWICE_MS`: drop it and return `STICK_PRESS_B_TWICE`;
       - with a click waiting longer: return `STICK_PRESS_B_ONCE` for it and keep the new click waiting from `now`;
       - with nothing waiting: start waiting from `now` and return `STICK_PRESS_NONE`.
    4. No event, with a click waiting longer than `STICK_TWICE_MS`: drop it and return `STICK_PRESS_B_ONCE`.
    5. Otherwise return `STICK_PRESS_NONE`.

- [ ] **Step 4: Run the tests and check that they pass**

Run: `chmod +x tests/button_press/run.sh && tests/button_press/run.sh`
Expected: `button_press: N checks, 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add sketch/sketch_jan12a/button_press.h tests/button_press
git commit -m "Tell one, two and held presses of Button B apart, for sticks with two buttons"
```

---

### Task 2: The tour's StickS3 mapping, tabs and quote timer

**Files:**
- Modify: `sketch/sketch_jan12a/guide_core.h`:
  - `#include "button_press.h"` below `#include <stdint.h>`;
  - new code directly after `guidePress()`, before `guideVoiceResult()`.
- Test: `tests/guide/test_guide.cpp`

**Interfaces:**
- Consumes: `StickPress`, `StickPressState`, `stickPressRead`, `stickPressWaiting` (Task 1); `GuideState`, `GuideButton`, `guidePress()` (existing).
- Produces:
  - `inline GuideButton guideS3Button(const GuideState& s, StickPress p);`. Never called with `STICK_PRESS_NONE`.
  - `inline int guideS3TabB(const GuideState& s, int kindB, int kindC);`. Returns the tab kind for B on the StickS3.
  - `inline bool guideQuoteEnds(uint32_t now, uint32_t until, const StickPressState& press);`. True when the quote's time is up and no B click is waiting.

- [ ] **Step 1: Write the failing tests** in `tests/guide/test_guide.cpp`, and call each from `main()`.

```cpp
static void s3_once_goes_on_where_C_does() {
  for (GuideStep st : {GUIDE_RETRY, GUIDE_ANSWER, GUIDE_PHOTO, GUIDE_SKY, GUIDE_MUSIC, GUIDE_GRID}) {
    GuideState s = at(st);
    CHECK(guideS3Button(s, STICK_PRESS_B_ONCE) == GUIDE_BTN_C);
  }
  for (GuideStep st : {GUIDE_ASK, GUIDE_DONE}) {
    GuideState s = at(st);
    CHECK(guideS3Button(s, STICK_PRESS_B_ONCE) == GUIDE_BTN_B);  // No next step there: the menu
  }
}

static void s3_twice_and_hold_are_the_menu_and_A_stays_A() {
  for (GuideStep st : {GUIDE_ASK, GUIDE_RETRY, GUIDE_ANSWER, GUIDE_PHOTO, GUIDE_SKY, GUIDE_MUSIC, GUIDE_GRID, GUIDE_DONE}) {
    GuideState s = at(st);
    CHECK(guideS3Button(s, STICK_PRESS_B_TWICE) == GUIDE_BTN_B);
    CHECK(guideS3Button(s, STICK_PRESS_B_HOLD) == GUIDE_BTN_B);
    CHECK(guideS3Button(s, STICK_PRESS_A) == GUIDE_BTN_A);
  }
}

static void s3_menu_once_moves_twice_and_hold_close() {
  GuideState s = at(GUIDE_PHOTO);
  guidePress(s, guideS3Button(s, STICK_PRESS_B_TWICE));
  CHECK(s.menuOpen && s.menuSel == 0);
  guidePress(s, guideS3Button(s, STICK_PRESS_B_ONCE));
  CHECK(s.menuOpen && s.menuSel == 1);
  guidePress(s, guideS3Button(s, STICK_PRESS_B_TWICE));
  CHECK(!s.menuOpen && s.step == GUIDE_PHOTO);
  guidePress(s, guideS3Button(s, STICK_PRESS_B_HOLD));
  CHECK(s.menuOpen);
  guidePress(s, guideS3Button(s, STICK_PRESS_B_HOLD));
  CHECK(!s.menuOpen && s.step == GUIDE_PHOTO);
}

static void s3_walk_whole_tour_with_once() {
  GuideState s = at(GUIDE_ANSWER);
  int presses = 0;
  while (s.step != GUIDE_DONE && presses < 50) {
    guidePress(s, guideS3Button(s, STICK_PRESS_B_ONCE));
    presses++;
  }
  CHECK(s.step == GUIDE_DONE && !s.menuOpen);
  CHECK(presses == 11);  // 3 steps with a quote (2 presses each), Music to Grid, 3 pages, Done
  guidePress(s, guideS3Button(s, STICK_PRESS_B_ONCE));
  CHECK(s.menuOpen);  // On Done, once is the menu
}

static void s3_end_tour_from_menu() {
  GuideState s = at(GUIDE_GRID, 1);
  guidePress(s, guideS3Button(s, STICK_PRESS_B_TWICE));
  guidePress(s, guideS3Button(s, STICK_PRESS_B_ONCE));
  guidePress(s, guideS3Button(s, STICK_PRESS_B_ONCE));
  CHECK(s.menuSel == 2);
  CHECK(guidePress(s, guideS3Button(s, STICK_PRESS_A)) == GUIDE_EV_FINISH);
  CHECK(s.step == GUIDE_OFF);
}

static void s3_tab_shows_what_once_does() {
  const int MENU = 19, LATER = 18, CANCEL = 1, NEXT = 0, NONE = -1;  // HINT_* values
  CHECK(guideS3TabB(at(GUIDE_ASK), MENU, NONE) == MENU);
  CHECK(guideS3TabB(at(GUIDE_RETRY), MENU, LATER) == LATER);
  CHECK(guideS3TabB(at(GUIDE_ANSWER), MENU, LATER) == LATER);
  CHECK(guideS3TabB(at(GUIDE_GRID, 3), MENU, LATER) == LATER);
  CHECK(guideS3TabB(at(GUIDE_DONE), MENU, NONE) == MENU);
  GuideState m = at(GUIDE_SKY);
  m.menuOpen = true;
  CHECK(guideS3TabB(m, CANCEL, NEXT) == NEXT);
}

static void s3_quote_waits_for_waiting_click() {
  StickPressState st = {false, 0};
  CHECK(!guideQuoteEnds(1899, 1900, st));
  CHECK(guideQuoteEnds(1900, 1900, st));
  stickPressRead(st, false, true, false, 1700);  // Tap shortly before the quote ends
  CHECK(!guideQuoteEnds(1950, 1900, st));        // Still waiting: the quote stays
  CHECK(stickPressRead(st, false, false, false, 2101) == STICK_PRESS_B_ONCE);
  CHECK(guideQuoteEnds(2101, 1900, st));
}
```

- [ ] **Step 2: Run the tests and check that they fail**

Run: `tests/guide/run.sh`
Expected: the compile fails with "use of undeclared identifier 'guideS3Button'".

- [ ] **Step 3: Implement the three functions in `guide_core.h`, after `guidePress()`.**
  - **Comment line above them:** "The StickS3 has no Button C: in the tour, B once, twice or held stands for a Plus2 button (spec: 2026-11-14-tour-sticks3-design.md)".
  - **`guideS3Button`:**
    - A gives `GUIDE_BTN_A`.
    - Twice and held give `GUIDE_BTN_B`.
    - Once gives `GUIDE_BTN_C` when C has a job in this state, otherwise `GUIDE_BTN_B`.
  - **"C has a job" comes from the state machine itself,** so the table can never drift from it: `GuideState copy = s; return guidePress(copy, GUIDE_BTN_C) != GUIDE_EV_NONE;`.
  - **`guideS3TabB`** returns `kindC` when once maps to C, otherwise `kindB`.
  - **`guideQuoteEnds`** is `!stickPressWaiting(press) && (int32_t)(now - until) >= 0`. This is the same time-up check `guideTick()` makes today.

- [ ] **Step 4: Run both test suites and check that they pass**

Run: `tests/guide/run.sh && tests/button_press/run.sh`
Expected: `guide: N checks, 0 failures` and `button_press: … 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add sketch/sketch_jan12a/guide_core.h tests/guide/test_guide.cpp
git commit -m "Map the StickS3's Button B to the tour's buttons and tabs"
```

---

### Task 3: Wire it into the tour

**Files:**
- Modify: `sketch/sketch_jan12a/guide.ino`:
  - the globals at the top;
  - `guideTabs()` (line ~51);
  - `guideStartNow()` (~315);
  - `guideStop()` (~336);
  - `guideDecorateScreen()` (~371);
  - `guideSerialKey()` (~426);
  - `guideTick()` (~463).

**Interfaces:**
- Consumes: `stickPressRead`, `StickPressState`, `StickPress` (Task 1); `guideS3Button`, `guideS3TabB`, `guideQuoteEnds` (Task 2). `ZITRO_STICKS3` comes from `board.h`.
- Produces: the serial command `guidekey o|t|h`, which stands for the StickS3's B pressed once, twice or held. It goes through `guideS3Button()` on either board.

- [ ] **Step 1: Add the board constant and the input state at the top of `guide.ino`**

`static const bool GUIDE_TWO_BUTTONS = ZITRO_STICKS3;  // The StickS3 has no Button C: see guide_core.h` and `static StickPressState guideS3In = {false, 0};`. This constant is the only place in the tour that names the board.

- [ ] **Step 2: Tabs.**
  - In `guideTabs()`, when `GUIDE_TWO_BUTTONS` is set: `kindB = guideS3TabB(guideState, kindB, kindC); kindC = HINT_NONE;`. Then call `drawButtonHints` as before.
  - Change `guideDecorateScreen()` to call `guideTabs(c, HINT_NONE, HINT_MENU, HINT_LATER)` instead of `drawButtonHints` directly. The tour's result views (through `guideDrawViewHints`) then get the same treatment.

- [ ] **Step 3: The press reader in `guideTick()`.** On the Plus2 (`!GUIDE_TWO_BUTTONS`) the code stays exactly as it is.
  - **On the StickS3,** read `clickedA = M5.BtnA.wasClicked()`, `clickedB = M5.BtnB.wasClicked()` and `heldB = M5.BtnB.wasHold()`.
  - **In the branch where `guideAcceptsPress()` is false,** any of the three wakes the stick as today, and `guideS3In = {false, 0}`.
  - **Otherwise:** `const StickPress p = stickPressRead(guideS3In, clickedA, clickedB, heldB, now);`.
  - **When `p != STICK_PRESS_NONE`:** the button is `guideS3Button(guideState, p)`, and the existing handling follows: `guideLastPress`, `resetToActiveState()`, `menuWasOpen`, `guideHandleEvent(guidePress(...))` and the `guideActive()` return.
  - **Quote screen:** in the `if (s.quote)` block, replace the time-up check `(int32_t)(now - guideQuoteUntil) >= 0` with `guideQuoteEnds(now, guideQuoteUntil, guideS3In)`. On the Plus2 `guideS3In` never waits, so nothing changes there.
  - **Shape the code so that both boards share the press handling.** For example, compute `bool pressed` and `GuideButton button` in an `if (GUIDE_TWO_BUTTONS) … else …` block. Use no `#if`, so `./verify.sh` compiles both paths on both boards.

- [ ] **Step 4: Starting and ending.**
  - In `guideStartNow()`, after `guideStart(guideState)`: `guideS3In = {false, 0};`.
  - In `guideStop()`, after `discardButtonA(800);`, forget M5Unified's pending click count on B the same way `discardButtonA()` does it for A (`sketch_jan12a.ino` ~2723): `M5.BtnB.setState(millis(), m5::Button_Class::state_decide_click_count); M5.BtnB.setState(millis(), m5::Button_Class::state_nochange);`.
  - The comment says why: "B's clicks in the tour would otherwise be decided 1 s later on the next screen: as B, as C, or as the setup gesture".
  - This runs on both boards (*Claude's call*: nothing visible changes on the Plus2).

- [ ] **Step 5: Serial.**
  - In `guideSerialKey()`, the keys `'o'`, `'t'` and `'h'` press `guideS3Button(guideState, STICK_PRESS_B_ONCE / _TWICE / _HOLD)`. `a`, `b` and `c` stay as they are.
  - Update the comment above it to "guidekey a|b|c, or o|t|h for the StickS3's Button B once, twice or held".

- [ ] **Step 6: Run the host tests and both builds**

Run: `tests/button_press/run.sh && tests/guide/run.sh && ./verify.sh`
Expected: `0 failures` twice, and both the Plus2 and the StickS3 builds succeed with no new warnings in `guide.ino`.

- [ ] **Step 7: Commit**

```bash
git add sketch/sketch_jan12a/guide.ino
git commit -m "Read Button B once, twice or held in the tour on the StickS3"
```

---

### Task 4: Docs

**Files:**
- Modify: `REQUIREMENTS.md`:
  - "Supported Boards", the StickS3 buttons bullet (line ~7);
  - "Requirements for the Guided Tour", "Flow and buttons" (~496–506) and the serial bullet (~518).
- Modify: `USERGUIDE.md`:
  - "Buttons on the M5Stack StickS3" (~142–149);
  - "Guided tour" (~182–196).
- Modify: `RELEASE_NOTES.md`

- [ ] **Step 1: `REQUIREMENTS.md`**
  - **Under "Flow and buttons",** after the bullet "C is next. …", add:
    > - StickS3 (no Button C): B once is next wherever C is next, and opens the menu where there is no next step (Ask, Done). B twice or held opens the menu, and closes it when it is open. In the menu, B once moves to the next row and A confirms. The tour reads B with `stickPressRead()` (`button_press.h`, `STICK_TWICE_MS` = 400 ms) instead of M5Unified's click count, which decides only after 1 s. A quote screen stays while a click is still being counted. B's tab shows what one press does, and there is no C tab. `guideS3Button()` maps each press to the Plus2 button, so the state machine is the same on both sticks
  - **At the end of the bullet "Menu: …",** add "(StickS3: see above)".
  - **Add the bullet** "- When the tour ends, pending clicks of Button B are forgotten, like Button A's, so they can't act on the next screen".
  - **In the serial bullet,** add `guidekey o|t|h` (the StickS3's B once, twice or held).
  - **In the StickS3 buttons bullet under "Supported Boards",** add "The guided tour reads B with `stickPressRead()` (`button_press.h`): once is next, twice or held is the menu (see Requirements for the Guided Tour)".
- [ ] **Step 2: `USERGUIDE.md`**
  - **Under "Guided tour",** after the paragraph that starts "The ▶ tab …", add:
    > **On the StickS3** the side button does it all: press it once to go on (▶), twice for the menu. Holding it opens the menu too. In the menu, one press moves to the next row, and the front button picks it.
  - **Under "Buttons on the M5Stack StickS3",** add the bullet "- In the guided tour, the side button goes on with one press and opens the menu with two."
- [ ] **Step 3: `RELEASE_NOTES.md`.** Add under today's date heading, or a new date heading if the day has changed. The bullet:
  > - **Tour on the StickS3**: press the side button once for the next step, twice for the menu. No more waiting after every press.
- [ ] **Step 4: Commit**

```bash
git add REQUIREMENTS.md USERGUIDE.md RELEASE_NOTES.md
git commit -m "Describe the tour's side button on the StickS3"
```

---

### Task 5: On the StickS3, with Matthias's hand on the stick

This needs Matthias. Do it together with him, and don't skip it: `guidekey` calls the mapping directly, so it never tests the real button timing.

- [ ] **Step 1: Check that the stick is free.**
  - Other sessions reflash it.
  - Run `lsof` on the port and check that the boot log matches this branch's build.
  - The StickS3 vanishes from USB in deep sleep. Ask Matthias to press its power button once, then wait for `/dev/cu.usbmodem*`.
- [ ] **Step 2: Flash and run a serial pre-check.**
  - Flash the app only, at `0x10000` (`--before default-reset --after hard-reset`), from `build/esp32s3/`.
  - Run `guide`, `guidetype Wie weit ist der Mond weg?`, `guidekey a`, then `guidekey o` until the step is Done, then `guidekey t`.
  - Expected: `menu=1` after `t`.
- [ ] **Step 3: Walk the tour with single presses at a child's pace.**
  - Matthias presses B once per step through the whole tour.
  - Expected: every press is one step, and the menu never opens.
  - If the menu opens at a normal pace, lower `STICK_TWICE_MS` (try 300). If a deliberate double click doesn't open it, raise it.
  - Write the final value into the spec, `REQUIREMENTS.md` and the tests, then rerun the host tests and `./verify.sh`.
  - Tell session ai-stick-0a the final value, because the whole firmware will use it.
- [ ] **Step 4: Check the menu and waking.**
  - Press B twice for the menu on Retry, a grid page and Done.
  - Hold B for the menu.
  - In the menu, press B once to move and A to confirm. Press B twice to close.
  - Let the screen go dark, then press B once. Expected: the stick only wakes.
  - On a quote screen ("Wo ist Orion?"), tap B just before it would end by itself. Expected: the star map shows, and the tour doesn't jump past it to Music.
- [ ] **Step 5: Check for leftover clicks.**
  - On a grid page, press B twice, then B once twice quickly to reach "Tour beenden", then A right away.
  - Expected: the home screen shows, and no setup page, no WiFi setup and no other screen follows within 2 s.
- [ ] **Step 6: Take screenshots.**
  - Run `scripts/capture_screens.py <port> shot <dir>` on Ask, a view with ▶, a grid page and the open menu.
  - Check that B's tab shows ⋯ / ▶ / ▼ as in the spec's sketch and that there's no C tab.
- [ ] **Step 7: Note the motion checks, without fixing them here.**
  - While walking the tour, note whether tilting slides the grid in the right direction and whether "Stell mich hochkant!" toggles the Moon picture.
  - Report both to Matthias. The StickS3's motion-sensor signs belong to the button UI work (see its spec, "Turning the stick on the StickS3").
- [ ] **Step 8: Commit any tuning,** then flash the release build back if a diagnostic build was used.

// Button B on both sticks (Matthias, 2026-12-15): a click goes forward at once, holding B opens the menu, and there's
// no double press. The decisions are in button_scheme.h (host-tested); this file reads B once per pass of loop(),
// works out what the screen offers (ButtonJobs) and hands the chosen job to the screen's handlers as a one-time press
// (board.h: buttonBClicked(), buttonCClicked(), buttonBDoubleClicked(), buttonPrintRequested()). The menu is the home
// menu with the screen's own rows on top (home_menu.ino).
#include "button_scheme.h"

static_assert(SCHEME_HINT_NONE == HINT_NONE && SCHEME_HINT_NEXT == HINT_NEXT && SCHEME_HINT_CANCEL == HINT_CANCEL &&
                  SCHEME_HINT_DELETE == HINT_DELETE && SCHEME_HINT_SPEAKER == HINT_SPEAKER &&
                  SCHEME_HINT_ZOOM == HINT_ZOOM && SCHEME_HINT_TEXT == HINT_TEXT && SCHEME_HINT_PAUSE == HINT_PAUSE &&
                  SCHEME_HINT_PLAY == HINT_PLAY && SCHEME_HINT_BACK == HINT_BACK && SCHEME_HINT_CUT == HINT_CUT &&
                  SCHEME_HINT_EARLIER == HINT_EARLIER && SCHEME_HINT_LATER == HINT_LATER &&
                  SCHEME_HINT_MENU == HINT_MENU,
              "button_scheme.h's tab kinds must be the sketch's HINT_* values");

// The jobs the trainer, the shop and the printer lists showed last: they draw their tabs on every screen they show
static ButtonJobs ownScreenJobs;

// A press a menu row hands out, for the pass after the one that chose it: that pass still sees A's click
static PressAction pendingPress = PRESS_NONE;
static bool pendingColours = false;
static bool pendingPrint = false;

// A press typed on serial ("bpress click|hold"), for tests without a hand on the stick
static int serialPress = 0;  // 1 click, 2 hold

// B's tab: what a click does, and after the hold bar what holding does, where that's something else
void drawJobTabs(M5Canvas& c, int rotation, int kindA, const ButtonJobs& j, bool invert) {
  drawButtonHints(c, rotation, kindA, schemeClickKind(j), HINT_NONE, invert, schemeHoldKind(j));
}

// The trainer, the shop and the printer lists: tabs and jobs together
void drawOwnScreenTabs(M5Canvas& c, int rotation, int kindA, int kindB, int kindC, bool invert) {
  ownScreenJobs = ButtonJobs();
  ownScreenJobs.kindB = kindB;
  ownScreenJobs.kindC = kindC;
  ownScreenJobs.holdIsB = true;
  drawJobTabs(c, rotation, kindA, ownScreenJobs, invert);
}

ButtonJobs timerListJobs() {
  ButtonJobs j;
  j.kindB = HINT_DELETE;
  j.kindC = timerCount > 1 ? HINT_NEXT : HINT_NONE;
  j.hasMenu = true;
  return j;
}

// A picture: B scrolls up and C down where it's taller than the screen; whichever scrolls down is the click
static ButtonJobs pictureJobs() {
  ButtonJobs j;
  j.hasMenu = true;
  j.printable = true;
  j.textRow = response.length() > 0;
  if (wolframMaxScrollOffset > 0) {
    j.kindB = HINT_BACK;
    j.kindC = HINT_NEXT;
    j.clickIsB = imageScrollDirection(M5.Display.getRotation(), false) > 0;
    j.otherDe = "Nach oben";
    j.otherEn = "Scroll up";
  }
  return j;
}

// The answer's own screens, from the loop's state
ButtonJobs mainButtonJobs() {
  ButtonJobs j;
  if (inTimerListMode) return timerListJobs();
  if (noTimersShown()) {
    j.kindB = HINT_BACK;
    j.clickGoesHome = true;
    return j;
  }
  j.hasMenu = true;
  if (currentDisplayMode == SHOW_MODEL && hasModel && activeFeature) {
    int kindB, kindC;
    modelJobKinds(kindB, kindC);
    j.kindB = kindB;
    j.kindC = kindC;
    const bool music = activeFeature == &FEATURE_MUSIC;
    j.clickIsB = music;  // a click pauses; the volume is in the menu
    j.colours = activeFeature->buttonBDouble != nullptr;
    j.textRow = music || kindC != HINT_TEXT;  // the text where the click doesn't go there
    j.printable = activeFeature == &FEATURE_WOLFRAM;
    j.featureRows = (uint8_t)modelFeatureRowCount();
    if (activeFeature == &FEATURE_PHYSICS) {
      j.otherDe = "Anders einstellen";
      j.otherEn = "Other setting";
    }
    return j;
  }
  if (currentDisplayMode == SHOW_IMAGE && hasImage) return pictureJobs();
  // Text: a click shows the picture or the view that came with it
  if ((hasImage || hasModel) && response.length() > 0) j.kindC = HINT_NEXT;
  j.printable = hasModel && activeFeature == &FEATURE_WOLFRAM;
  return j;
}

static ButtonJobs currentButtonJobs() {
  if (inPrinterSelectionMode || vocabActive() || shopActive()) {
    // A screen of theirs without tabs (the trainer's QR code or a message): B leaves it, as every button does there
    if (ownScreenJobs.kindB == HINT_NONE && ownScreenJobs.kindC == HINT_NONE) {
      ButtonJobs leave;
      leave.kindB = HINT_BACK;
      leave.holdIsB = true;
      return leave;
    }
    return ownScreenJobs;
  }
  return mainButtonJobs();
}

static void routerSetPress(PressAction a) {
  routedB = a == PRESS_B;
  routedC = a == PRESS_C;
}

// Runs once per pass of loop(), after the timer alert and before every screen's own handling. True when it opened the
// menu or went home, so loop() returns before anything else reads the same press.
bool buttonRouterPass() {
  routedB = routedC = routedColours = routedPrint = false;
  // A menu row chosen on the pass before
  if (pendingPress != PRESS_NONE || pendingColours || pendingPrint) {
    routerSetPress(pendingPress);
    routedColours = pendingColours;
    routedPrint = pendingPrint;
    pendingPress = PRESS_NONE;
    pendingColours = pendingPrint = false;
    return false;
  }
  // These read their own presses (menuPressRead): the tour, the menu, the lists of the trainer and the shop
  if (guideActive() || homeMenuActive() || vocabListActive() || shopMenuActive()) return false;

  bool click = M5.BtnB.wasClicked() || serialPress == 1;
  bool hold = M5.BtnB.wasHold() || serialPress == 2;
  serialPress = 0;
  if (!click && !hold) return false;
  // A press on a dark screen only wakes it and shows what was there, as A does; a press just after it lit up does
  // nothing, so a second tap can't act on a screen the child hasn't seen yet
  if (displaySleeping || currentPowerState != POWER_ACTIVE || wakeFromLightSleep || inWakeCooldown()) {
    forgetButtonBClicks();
    if (!wakeFromLightSleep && !inWakeCooldown()) {
      resetToActiveState();
      timeWokeFromSleep = millis();
      redrawPreviousResult();
    }
    return false;
  }
  const ButtonJobs j = currentButtonJobs();
  const PressAction a = hold ? schemeHold(j) : schemeClick(j);
  Serial.printf("Button B %s: %s\n", hold ? "held" : "click",
                a == PRESS_B ? "B" : a == PRESS_C ? "C" : a == PRESS_MENU ? "menu" : a == PRESS_HOME ? "home" : "-");
  switch (a) {
    case PRESS_MENU:
      homeMenuOpenWith(j);
      return true;
    case PRESS_HOME:
      goHomeScreen();
      resetToActiveState();
      return true;
    default:
      routerSetPress(a);
      return false;
  }
}

// A row the screen put on top of the menu. The menu has closed and the screen under it is back.
void buttonContextChoose(const ButtonJobs& j, const ContextItem& item) {
  (void)j;
  switch (item.row) {
    case CTX_FEATURE:
      if (activeFeature && activeFeature->menuRowChoose) activeFeature->menuRowChoose(item.index);
      break;
    case CTX_PRINT:
      pendingPrint = true;
      break;
    case CTX_OTHER_JOB:
      pendingPress = (PressAction)item.press;
      break;
    case CTX_COLOURS:
      pendingColours = true;
      break;
    case CTX_TEXT:
      if (currentDisplayMode == SHOW_MODEL) leaveModelView();
      currentDisplayMode = SHOW_TEXT;
      drawScreen(response);
      break;
  }
  resetToActiveState();
}

// Serial: "bpress click" or "bpress hold" presses B on the next pass
void buttonRouterSerial(const String& line) {
  const String what = line.substring(7);
  if (what == "click") serialPress = 1;
  else if (what == "hold") serialPress = 2;
  else Serial.println("bpress click|hold");
}

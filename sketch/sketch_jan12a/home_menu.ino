// The menu, the only one on both sticks (Matthias, 2026-12-15: "ein Menü überall"). Holding B opens it everywhere, and
// a click does too where the screen has nothing to go forward to (the home screen, a plain answer). On top come the
// rows of the screen it opened over (button_scheme.h: print, the job the click doesn't take, coloured notes, the
// text, a view's own rows), the first one selected; then the stick's functions ("Timer anzeigen" on top), a line and
// 16 example questions that open their view from a fixed answer, without the AI. It presses like every list: each
// click of B = next row, holding B = close, A = choose (menuPressRead()). The screen under it stays (a 3D view only
// pauses) until a row below the screen's own rows is chosen.
// Spec: docs/superpowers/specs/2026-11-15-home-menu-design.md
#include "home_menu_core.h"
#include "home_menu_icons.h"

static bool homeOn = false;
static uint8_t homeSel = 0;
static uint32_t homeLastPress = 0;
static bool homeWasAsleep = false;
static ButtonJobs homeJobs;                  // the screen the menu opened over
static ContextItem homeCtx[CONTEXT_MAX];     // its rows, on top
static int homeCtxCount = 0;

static int homeRowCountNow() { return homeCtxCount + HOME_ROW_COUNT; }
static void homeLeaveModelView();

bool homeMenuActive() { return homeOn; }

// Deep sleep: the menu doesn't come back after the wake
void homeMenuStop() { homeOn = false; }

static const char* homeRowLabel(int row) {
  const bool german = deviceLanguageIsGerman();
  if (row < homeCtxCount) {
    const ContextItem& item = homeCtx[row];
    if (item.row == CTX_FEATURE) return activeFeature->menuRowLabel(item.index, german);
    return schemeContextLabel(homeJobs, item, german);
  }
  row -= homeCtxCount;
  const int q = homeRowQuestion(row);
  if (q < 0) return HOME_FUNCTION_LABELS[row][german ? 0 : 1];
  return german ? HOME_QUESTIONS[q].labelDe : HOME_QUESTIONS[q].labelEn;
}

// A row's icon in the row's ink: white on black, black on the selected white row (Matthias, 2026-11-16)
// A screen's own row: the tab symbol of its job, a small printer or three coloured notes
static void homeDrawContextIcon(M5Canvas& c, const ContextItem& item, int x, int y, bool selected) {
  const uint16_t ink = selected ? TFT_BLACK : TFT_WHITE;
  const int cx = x + HOME_ICON_SIZE / 2, cy = y + HOME_ICON_SIZE / 2;
  switch (item.row) {
    case CTX_PRINT:
      c.drawRect(cx - 5, cy - 8, 10, 5, ink);   // paper
      c.fillRoundRect(cx - 9, cy - 3, 18, 8, 2, ink);  // the printer
      c.fillRect(cx - 5, cy + 5, 10, 4, ink);   // the page coming out
      break;
    case CTX_COLOURS:
      c.fillCircle(cx - 6, cy + 3, 3, 0xF800);
      c.fillCircle(cx, cy - 2, 3, 0x07E0);
      c.fillCircle(cx + 6, cy + 3, 3, 0x041F);
      break;
    case CTX_FEATURE:
      drawHintSymbol(c, HINT_SPEAKER + 2, cx, cy, false, ink);
      break;
    default:
      drawHintSymbol(c, item.kind, cx, cy, false, ink);
      break;
  }
}

static void homeDrawIcon(M5Canvas& c, int row, int x, int y, bool selected) {
  if (row < homeCtxCount) {
    homeDrawContextIcon(c, homeCtx[row], x, y, selected);
    return;
  }
  row -= homeCtxCount;
  const uint8_t* cover = HOME_ROW_ICONS[row];
  for (int j = 0; j < HOME_ICON_SIZE; j++) {
    for (int i = 0; i < HOME_ICON_SIZE; i++) {
      const uint8_t v = cover[j * HOME_ICON_SIZE + i];
      if (!v) continue;
      const uint8_t g = selected ? 255 - v : v;
      c.drawPixel(x + i, y + j, c.color565(g, g, g));
    }
  }
}

void homeMenuRedraw() {
  if (!homeOn) return;
  M5.Display.setRotation(getLandscapeRotation());
  M5Canvas c(&M5.Display);
  c.setPsram(true);
  if (!c.createSprite(WIDTH, HEIGHT) && modelViewActive()) {
    homeLeaveModelView();  // The view under it holds a sprite of its own: give it back, so the menu shows
    homeCtxCount = 0;      // Its rows belonged to the view
    homeSel = 0;
    c.createSprite(WIDTH, HEIGHT);
  }
  if (!c.getBuffer()) {
    Serial.println("Home menu: no memory for the screen");
    homeOn = false;  // Never an open menu nobody can see
    return;
  }
  c.fillSprite(TFT_BLACK);
  c.setFreeFont(FontManager::getFont12pt());
  c.setTextDatum(ML_DATUM);
  const int n = homeRowCountNow();
  const int first = homeFirstVisible(homeSel, n);
  for (int k = 0; k < 3; k++) {
    const int row = first + k;
    const int y = 14 + k * 36;
    // A line under the screen's own rows, and one above the questions
    if ((homeCtxCount > 0 && row == homeCtxCount) || row == homeCtxCount + HOME_FN_COUNT) {
      c.drawFastHLine(20, y - 3, 204, 0x7BEF);
    }
    const bool on = row == homeSel;
    const uint16_t ink = on ? TFT_BLACK : TFT_WHITE;
    if (on) c.fillRoundRect(20, y, 204, 30, 6, TFT_WHITE);
    const int cy = y + 15;
    homeDrawIcon(c, row, HOME_ICON_X, cy - HOME_ICON_SIZE / 2, on);
    c.setTextColor(ink);
    c.drawString(homeRowLabel(row), 50, cy);
  }
  c.fillRoundRect(230, 14, 4, 102, 2, 0x31A6);
  c.fillRoundRect(230, 14 + first * 102 / n, 4, 102 * 3 / n, 2, 0xAD55);
  // A chooses; a click of B is the next row, holding it closes the menu
  drawButtonHints(c, M5.Display.getRotation(), HINT_OK, HINT_NEXT, HINT_NONE, false, HINT_CANCEL);
  captureCanvas(c);
  c.pushSprite(0, 0);
  c.deleteSprite();
}

// An open 3D view gives its memory back before a function or a question runs
static void homeLeaveModelView() {
  modelViewEnd();
  if (currentDisplayMode == SHOW_MODEL) {
    currentDisplayMode = SHOW_TEXT;
    modelResetRotateToggle = true;
  }
}

// Opens the menu over the screen `j` describes, with its rows on top and the first of them selected
void homeMenuOpenWith(const ButtonJobs& j) {
  homeJobs = j;
  homeCtxCount = schemeContextRows(j, homeCtx);
  homeOn = true;
  homeSel = 0;  // the screen's first row, else "Timer anzeigen"
  homeLastPress = millis();
  homeWasAsleep = false;
  resetToActiveState();
  Serial.printf("Home menu: open, %d row(s) of the screen on top\n", homeCtxCount);
  homeMenuRedraw();
}

// The home screen's menu, with no rows of a screen on top
void homeMenuOpen() { homeMenuOpenWith(ButtonJobs()); }

static void homeMenuClose() {
  homeOn = false;
  Serial.println("Home menu: closed");
  redrawPreviousResult();
}

// As a spoken question blocks it: the night lock holds for learning and playing, not for the timers, the
// settings or closing
static bool homeMenuNightLocked(int row) {
  if (!homeMenuBlockedAtNight(row) || !parentalLockEnabled || !isRestrictedHours()) return false;
  Serial.println("Home menu: parental lock is on and the time is restricted (8pm-6am)");
  showNightLockAndSleep();
  return true;
}

// As a spoken question waits for WiFi: on the WiFi page. No known network around: the setup page.
static bool homeMenuWaitForWifi() {
  if (wifiLinkUp() || wifiWaitForLink(WIFI_QUESTION_WAIT_MS, WIFI_SHOW_PAGE)) return true;
  Serial.println("Home menu: no known WiFi found - opening setup");
  wifiPageShow(WIFI_PAGE_NONE);
  delay(2000);
  startAPMode();
  return false;
}

// One of the example questions: its fixed answer goes the way a spoken question's answer goes, so the view,
// the text, the tabs, printing and follow-up questions work the same. No AI, no read-aloud.
void homeAskQuestion(int index) {
  if (index < 0 || index >= HOME_QUESTION_COUNT) return;
  const HomeQuestion& q = HOME_QUESTIONS[index];
  const bool german = deviceLanguageIsGerman();
  Serial.printf("Home menu: question %d, %s\n", index + 1, q.model[0] ? q.model : q.imageQuery);
  homeLeaveModelView();
  resetToActiveState();
  if (!homeMenuWaitForWifi()) return;
  GPTResponse r{};
  r.valid = true;
  r.answer = german ? q.answerDe : q.answerEn;
  r.model = q.model;
  r.imageQuery = q.imageQuery;
  showAnswer(r, german ? q.labelDe : q.labelEn, false);
}

static void homeMenuChoose(int row) {
  Serial.printf("Home menu: row %d chosen\n", row + 1);
  if (row < homeCtxCount) {
    const ContextItem item = homeCtx[row];
    // A view's switch ("Ton an"): the menu stays open and shows the row's new label
    if (item.row == CTX_FEATURE && activeFeature && activeFeature->menuRowChoose &&
        activeFeature->menuRowChoose(item.index)) {
      homeMenuRedraw();
      return;
    }
    homeOn = false;
    if (item.row != CTX_FEATURE) {
      redrawPreviousResult();  // the screen under the menu, before its job runs on it
      buttonContextChoose(homeJobs, item);
    } else {
      redrawPreviousResult();
    }
    return;
  }
  row -= homeCtxCount;
  homeOn = false;
  if (row == HOME_FN_CLOSE) {  // "Menü schliessen": back to the screen under the menu
    redrawPreviousResult();
    return;
  }
  // Every other row leaves the screen under the menu
  inTimerListMode = false;
  homeLeaveModelView();
  if (homeMenuNightLocked(row)) return;
  const int q = homeRowQuestion(row);
  if (q >= 0) {
    homeAskQuestion(q);
    return;
  }
  switch (row) {
    case HOME_FN_TIMERS:
      showTimerList(false);
      break;
    case HOME_FN_TOUR:
      guideStartNow();
      break;
    case HOME_FN_SURPRISE:
      showSurprise();
      break;
    case HOME_FN_WORDS:  // the list practised last, else the choice of lists
      if (homeMenuWaitForWifi() && !vocabStart("practice")) redrawPreviousResult();
      break;
    case HOME_FN_SETTINGS:
      openSettings();
      break;
    default:  // "Menü schliessen"
      redrawPreviousResult();
      break;
  }
}

void homeMenuPressed(HomePress press) {
  switch (homeMenuPress(homeSel, press, homeRowCountNow())) {
    case HOME_ACT_REDRAW:
      homeMenuRedraw();
      break;
    case HOME_ACT_CLOSE:
      homeMenuClose();
      break;
    case HOME_ACT_CHOOSE:
      homeMenuChoose(homeSel);
      break;
  }
}

void homeMenuTick() {
  const uint32_t now = millis();
  const bool awake = !displaySleeping && currentPowerState == POWER_ACTIVE && !wakeFromLightSleep;
  if (awake && homeWasAsleep) homeMenuRedraw();
  homeWasAsleep = !awake;

  // Each click of B is the next row at once, holding B closes, C isn't read (menuPressRead, home_menu_core.h). B's
  // clicks are forgotten as they come, so they never add up to a single, double or triple press for loop() later.
  const bool clickedB = M5.BtnB.wasClicked();
  const bool held = M5.BtnB.wasHold();
  const MenuPress press = menuPressRead(M5.BtnA.wasClicked(), clickedB, held);
  if (clickedB || held) forgetButtonBClicks();
  const bool pressA = press == MENU_PRESS_A;
  const bool pressNext = press == MENU_PRESS_NEXT;
  const bool pressBack = press == MENU_PRESS_BACK;
  if (!guideAcceptsPress(awake, inWakeCooldown())) {
    if (pressA || pressNext || pressBack) {
      homeLastPress = now;
      timeWokeFromSleep = now;  // the cooldown, so a second tap doesn't act on a screen that has just come back
      resetToActiveState();
      homeMenuRedraw();
    }
    return;
  }
  if (guideKeepAwake(now, homeLastPress)) lastActivityTime = now;
  if (pressA || pressNext || pressBack) {
    homeLastPress = now;
    resetToActiveState();
    // The same click's late single-click must not start a recording, and taps while an answer loads mustn't queue
    if (pressA) discardButtonA(0);
    homeMenuPressed(homePressFromMenu(press));
    if (pressA) discardButtonA(0);
    forgetButtonBClicks();  // taps while a chosen view loaded
  }
}

// Serial: "home" opens the menu, "home <n>" chooses row n (1 to 22), "homekey a|b|c" presses in the open menu
void homeMenuSerial(const String& line) {
  if (line == "home") {
    homeMenuOpen();
    return;
  }
  if (line.startsWith("homekey ") && line.length() > 8) {
    if (!homeOn) {
      Serial.println("Home menu: not open");
      return;
    }
    const char k = line[8];
    homeMenuPressed(k == 'a' ? HOME_PRESS_A : k == 'b' ? HOME_PRESS_NEXT : HOME_PRESS_BACK);
    return;
  }
  const int n = line.substring(5).toInt();
  if (n < 1 || n > HOME_ROW_COUNT) {
    Serial.printf("Home menu: rows 1 to %d\n", HOME_ROW_COUNT);
    return;
  }
  if (!homeOn) homeCtxCount = 0;  // the home menu's own rows, as on the home screen
  homeSel = (uint8_t)(homeCtxCount + n - 1);
  homeMenuChoose(homeCtxCount + n - 1);
}

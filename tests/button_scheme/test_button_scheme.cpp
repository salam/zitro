// The press scheme on both sticks (Matthias, 2026-12-15): click = forward at once, hold = menu, no double press.
#include <cstring>
#include <initializer_list>
#include "../physics/test_common.h"
#include "../../sketch/sketch_jan12a/button_scheme.h"

static ButtonJobs jobs(int8_t b, int8_t c) {
  ButtonJobs j;
  j.kindB = b;
  j.kindC = c;
  j.hasMenu = true;
  return j;
}

// UTF-8 characters, as the menu font draws them
static int glyphs(const char* s) {
  int n = 0;
  for (; *s; s++) if ((*s & 0xC0) != 0x80) n++;
  return n;
}

static void testHomeAndText() {
  ButtonJobs home = jobs(SCHEME_HINT_NONE, SCHEME_HINT_NONE);
  CHECK(schemeClick(home) == PRESS_MENU);
  CHECK(schemeHold(home) == PRESS_MENU);
  CHECK(schemeClickKind(home) == SCHEME_HINT_MENU);
  CHECK(schemeHoldKind(home) == SCHEME_HINT_NONE);  // the same: one plain tab
  ContextItem rows[CONTEXT_MAX];
  CHECK(schemeContextRows(home, rows) == 0);

  ButtonJobs textWithPicture = jobs(SCHEME_HINT_NONE, SCHEME_HINT_NEXT);
  CHECK(schemeClick(textWithPicture) == PRESS_C);
  CHECK(schemeHold(textWithPicture) == PRESS_MENU);
  CHECK(schemeClickKind(textWithPicture) == SCHEME_HINT_NEXT);
  CHECK(schemeHoldKind(textWithPicture) == SCHEME_HINT_MENU);
}

static void testNoTimers() {
  ButtonJobs j;
  j.kindB = SCHEME_HINT_BACK;
  j.clickGoesHome = true;
  CHECK(schemeClick(j) == PRESS_HOME);
  CHECK(schemeHold(j) == PRESS_HOME);
  CHECK(schemeClickKind(j) == SCHEME_HINT_BACK);
  CHECK(schemeHoldKind(j) == SCHEME_HINT_NONE);
}

static void testViews() {
  // A plain view: zoom and the text. The click goes to the text, zoom is in the menu.
  ButtonJobs view = jobs(SCHEME_HINT_NONE, SCHEME_HINT_TEXT);
  view.kindB = SCHEME_HINT_ZOOM;
  CHECK(schemeClick(view) == PRESS_C);
  ContextItem rows[CONTEXT_MAX];
  CHECK(schemeContextRows(view, rows) == 1);
  CHECK(rows[0].row == CTX_OTHER_JOB && rows[0].press == PRESS_B && rows[0].kind == SCHEME_HINT_ZOOM);
  CHECK(strcmp(schemeContextLabel(view, rows[0], true), "Zoom") == 0);

  // Music: a click pauses; volume, coloured notes and the text are in the menu
  ButtonJobs music = jobs(SCHEME_HINT_PAUSE, SCHEME_HINT_SPEAKER + 2);
  music.clickIsB = true;
  music.colours = true;
  music.textRow = true;
  CHECK(schemeClick(music) == PRESS_B);
  CHECK(schemeClickKind(music) == SCHEME_HINT_PAUSE);
  CHECK(schemeHoldKind(music) == SCHEME_HINT_MENU);
  CHECK(schemeContextRows(music, rows) == 3);
  CHECK(rows[0].row == CTX_OTHER_JOB && rows[0].press == PRESS_C);
  CHECK(strcmp(schemeContextLabel(music, rows[0], true), "Lautstärke") == 0);
  CHECK(rows[1].row == CTX_COLOURS);
  CHECK(rows[2].row == CTX_TEXT);

  // The wave lab: its own row first
  ButtonJobs lab = jobs(SCHEME_HINT_NONE, SCHEME_HINT_NONE);
  lab.featureRows = 1;
  lab.textRow = true;
  CHECK(schemeClick(lab) == PRESS_MENU);
  CHECK(schemeContextRows(lab, rows) == 2);
  CHECK(rows[0].row == CTX_FEATURE && rows[0].index == 0);
  CHECK(rows[1].row == CTX_TEXT);

  // Physics: the other setting has its own label
  ButtonJobs physics = jobs(SCHEME_HINT_NEXT, SCHEME_HINT_TEXT);
  physics.otherDe = "Anders einstellen";
  physics.otherEn = "Other setting";
  CHECK(schemeContextRows(physics, rows) == 1);
  CHECK(strcmp(schemeContextLabel(physics, rows[0], true), "Anders einstellen") == 0);
  CHECK(strcmp(schemeContextLabel(physics, rows[0], false), "Other setting") == 0);
}

static void testPicture() {
  // A picture that scrolls: the click scrolls down, up is in the menu with printing and the text
  ButtonJobs pic = jobs(SCHEME_HINT_BACK, SCHEME_HINT_NEXT);
  pic.printable = true;
  pic.textRow = true;
  pic.otherDe = "Nach oben";
  pic.otherEn = "Scroll up";
  CHECK(schemeClick(pic) == PRESS_C);
  ContextItem rows[CONTEXT_MAX];
  CHECK(schemeContextRows(pic, rows) == 3);
  CHECK(rows[0].row == CTX_PRINT);
  CHECK(rows[1].row == CTX_OTHER_JOB && rows[1].press == PRESS_B);
  CHECK(strcmp(schemeContextLabel(pic, rows[1], true), "Nach oben") == 0);
  CHECK(rows[2].row == CTX_TEXT);
  // Held the other way round, B scrolls down: the click is B's, and up is C's
  pic.clickIsB = true;
  CHECK(schemeClick(pic) == PRESS_B);
  CHECK(schemeContextRows(pic, rows) == 3);
  CHECK(rows[1].press == PRESS_C);
  // A picture that fits: the click opens the menu
  ButtonJobs fits = jobs(SCHEME_HINT_NONE, SCHEME_HINT_NONE);
  fits.printable = true;
  CHECK(schemeClick(fits) == PRESS_MENU);
  CHECK(schemeContextRows(fits, rows) == 1);
}

static void testTimerList() {
  ButtonJobs two = jobs(SCHEME_HINT_DELETE, SCHEME_HINT_NEXT);
  CHECK(schemeClick(two) == PRESS_C);  // next timer
  ContextItem rows[CONTEXT_MAX];
  CHECK(schemeContextRows(two, rows) == 1);
  CHECK(rows[0].press == PRESS_B);
  CHECK(strcmp(schemeContextLabel(two, rows[0], true), "Timer löschen") == 0);
  // One timer: a click never deletes, it opens the menu with "Timer löschen" on top
  ButtonJobs one = jobs(SCHEME_HINT_DELETE, SCHEME_HINT_NONE);
  CHECK(schemeClick(one) == PRESS_MENU);
  CHECK(schemeContextRows(one, rows) == 1);
  CHECK(rows[0].press == PRESS_B && rows[0].kind == SCHEME_HINT_DELETE);
}

static void testOwnMenus() {
  // Printer lists: click = next printer, hold = back; no shared menu
  ButtonJobs print;
  print.kindB = SCHEME_HINT_CANCEL;
  print.kindC = SCHEME_HINT_NEXT;
  print.holdIsB = true;
  CHECK(schemeClick(print) == PRESS_C);
  CHECK(schemeHold(print) == PRESS_B);
  CHECK(schemeClickKind(print) == SCHEME_HINT_NEXT);
  CHECK(schemeHoldKind(print) == SCHEME_HINT_CANCEL);
  ContextItem rows[CONTEXT_MAX];
  CHECK(schemeContextRows(print, rows) == 0);
  // Only one printer: click and hold both cancel, one plain tab
  print.kindC = SCHEME_HINT_NONE;
  CHECK(schemeClick(print) == PRESS_B);
  CHECK(schemeHold(print) == PRESS_B);
  CHECK(schemeHoldKind(print) == SCHEME_HINT_NONE);
}

static void testLabelsFit() {
  const int8_t kinds[] = {SCHEME_HINT_BACK, SCHEME_HINT_ZOOM, SCHEME_HINT_PAUSE, SCHEME_HINT_PLAY, SCHEME_HINT_DELETE,
                          SCHEME_HINT_TEXT, SCHEME_HINT_CUT, SCHEME_HINT_CANCEL, SCHEME_HINT_NEXT, SCHEME_HINT_LATER,
                          SCHEME_HINT_SPEAKER + 3};
  for (int8_t k : kinds) {
    CHECK(glyphs(schemeKindLabel(k, true)) <= 17);
    CHECK(glyphs(schemeKindLabel(k, false)) <= 17);
  }
  ButtonJobs j;
  for (uint8_t r : {CTX_PRINT, CTX_COLOURS, CTX_TEXT}) {
    ContextItem item{r, 0, SCHEME_HINT_NONE, 0};
    CHECK(glyphs(schemeContextLabel(j, item, true)) <= 17);
    CHECK(glyphs(schemeContextLabel(j, item, false)) <= 17);
  }
}

static void testNoMenuNoRows() {
  ButtonJobs j;
  j.kindB = SCHEME_HINT_ZOOM;
  j.printable = true;
  ContextItem rows[CONTEXT_MAX];
  CHECK(schemeContextRows(j, rows) == 0);
  CHECK(schemeHold(j) == PRESS_NONE);
}

int main() {
  testHomeAndText();
  testNoTimers();
  testViews();
  testPicture();
  testTimerList();
  testOwnMenus();
  testLabelsFit();
  testNoMenuNoRows();
  return finish("button scheme");
}

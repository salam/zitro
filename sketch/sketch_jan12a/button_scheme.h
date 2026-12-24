// How Button B works on both sticks (Matthias, 2026-12-15): a click goes forward at once, holding B opens the menu,
// and there's no double press. The StickS3 has only B at its side, and the Plus2's small Button C does nothing.
// Each screen still has the two jobs B and C had (scroll up / down, zoom / text, delete / next): a click does one of
// them, and the menu that holding B opens offers the other one on top of the home menu's rows ("one menu everywhere").
// Plain C++, tested on the host: tests/button_scheme/run.sh
#pragma once

#include <stdint.h>

// The tab kinds this header needs. They are the sketch's HINT_* values; sketch_jan12a.ino checks that they match.
static const int8_t SCHEME_HINT_NONE = -1;
static const int8_t SCHEME_HINT_NEXT = 0;
static const int8_t SCHEME_HINT_CANCEL = 1;
static const int8_t SCHEME_HINT_DELETE = 3;
static const int8_t SCHEME_HINT_SPEAKER = 4;  // plus 0 to 3 sound waves
static const int8_t SCHEME_HINT_ZOOM = 11;
static const int8_t SCHEME_HINT_TEXT = 12;
static const int8_t SCHEME_HINT_PAUSE = 13;
static const int8_t SCHEME_HINT_PLAY = 14;
static const int8_t SCHEME_HINT_BACK = 15;
static const int8_t SCHEME_HINT_CUT = 16;
static const int8_t SCHEME_HINT_EARLIER = 17;
static const int8_t SCHEME_HINT_LATER = 18;
static const int8_t SCHEME_HINT_MENU = 19;

// What a screen's buttons do. kindB and kindC are the jobs B and C had there, as their tab symbols.
struct ButtonJobs {
  int8_t kindB = SCHEME_HINT_NONE;
  int8_t kindC = SCHEME_HINT_NONE;
  bool clickIsB = false;       // a click does B's job even where C has one (music: pause; a picture whose B scrolls down)
  bool hasMenu = false;        // holding B opens the menu, with this screen's rows on top
  bool holdIsB = false;        // holding B is B's job, no menu (printer lists; the trainer and the shop: their own menu)
  bool clickGoesHome = false;  // "Keine Timer aktiv.": every press goes back to the home screen
  bool printable = false;      // the menu offers "Drucken"
  bool textRow = false;        // the menu offers "Text zeigen" (the written answer)
  bool colours = false;        // the menu offers "Farbige Noten" (music; was B's double click)
  uint8_t featureRows = 0;     // a view's own rows (the wave lab's "Ton an"), on top of the menu
  const char* otherDe = nullptr;  // the menu's label for the job a click doesn't take, where its kind's label
  const char* otherEn = nullptr;  // doesn't fit ("Anders einstellen", "Nach oben")
};

enum PressAction : uint8_t { PRESS_NONE, PRESS_B, PRESS_C, PRESS_MENU, PRESS_HOME };

inline bool schemeHasJob(int8_t kind) { return kind != SCHEME_HINT_NONE; }

// A click: the forward job. C's job where the screen has one (next, the picture, the view, the text), else B's,
// except deleting a timer, which never happens on one click. No job: the menu.
inline PressAction schemeClick(const ButtonJobs& j) {
  if (j.clickGoesHome) return PRESS_HOME;
  if (j.clickIsB && schemeHasJob(j.kindB)) return PRESS_B;
  if (schemeHasJob(j.kindC)) return PRESS_C;
  if (schemeHasJob(j.kindB) && j.kindB != SCHEME_HINT_DELETE) return PRESS_B;
  return j.hasMenu ? PRESS_MENU : PRESS_NONE;
}

// Holding B: the menu, or B's job where the screen has its own way back
inline PressAction schemeHold(const ButtonJobs& j) {
  if (j.clickGoesHome) return PRESS_HOME;
  if (j.holdIsB) return schemeHasJob(j.kindB) ? PRESS_B : PRESS_NONE;
  return j.hasMenu ? PRESS_MENU : PRESS_NONE;
}

inline int8_t schemeActionKind(const ButtonJobs& j, PressAction a) {
  switch (a) {
    case PRESS_B: return j.kindB;
    case PRESS_C: return j.kindC;
    case PRESS_MENU: return SCHEME_HINT_MENU;
    case PRESS_HOME: return SCHEME_HINT_BACK;
    default: return SCHEME_HINT_NONE;
  }
}

// B's tab: what a click does, and (after the hold bar) what holding does, where that's something else
inline int8_t schemeClickKind(const ButtonJobs& j) { return schemeActionKind(j, schemeClick(j)); }

inline int8_t schemeHoldKind(const ButtonJobs& j) {
  const PressAction hold = schemeHold(j);
  if (hold == schemeClick(j)) return SCHEME_HINT_NONE;
  return schemeActionKind(j, hold);
}

// The rows a screen puts on top of the menu, in this order
enum ContextRow : uint8_t { CTX_FEATURE, CTX_PRINT, CTX_OTHER_JOB, CTX_COLOURS, CTX_TEXT };

struct ContextItem {
  uint8_t row;     // ContextRow
  uint8_t index;   // CTX_FEATURE: the view's row
  int8_t kind;     // CTX_OTHER_JOB: the job's tab kind
  uint8_t press;   // CTX_OTHER_JOB: PRESS_B or PRESS_C
};

static const int CONTEXT_MAX = 8;

// The job a click doesn't take, if the screen has one
inline PressAction schemeOtherJob(const ButtonJobs& j) {
  const PressAction click = schemeClick(j);
  if (click == PRESS_C && schemeHasJob(j.kindB)) return PRESS_B;
  if (click == PRESS_B && schemeHasJob(j.kindC)) return PRESS_C;
  if (click == PRESS_MENU && j.kindB == SCHEME_HINT_DELETE) return PRESS_B;  // the last timer: delete it
  return PRESS_NONE;
}

// Fills `out` and returns how many rows the screen adds (0 to CONTEXT_MAX)
inline int schemeContextRows(const ButtonJobs& j, ContextItem out[CONTEXT_MAX]) {
  if (!j.hasMenu) return 0;
  int n = 0;
  for (int i = 0; i < j.featureRows && n < CONTEXT_MAX; i++) out[n++] = {CTX_FEATURE, (uint8_t)i, SCHEME_HINT_NONE, 0};
  if (j.printable && n < CONTEXT_MAX) out[n++] = {CTX_PRINT, 0, SCHEME_HINT_NONE, 0};
  const PressAction other = schemeOtherJob(j);
  if (other != PRESS_NONE && n < CONTEXT_MAX) {
    out[n++] = {CTX_OTHER_JOB, 0, schemeActionKind(j, other), (uint8_t)other};
  }
  if (j.colours && n < CONTEXT_MAX) out[n++] = {CTX_COLOURS, 0, SCHEME_HINT_NONE, 0};
  if (j.textRow && n < CONTEXT_MAX) out[n++] = {CTX_TEXT, 0, SCHEME_HINT_TEXT, 0};
  return n;
}

// A job's name in the menu, from its tab kind. At most 17 characters, so it fits next to the scroll bar.
inline const char* schemeKindLabel(int8_t kind, bool german) {
  if (kind >= SCHEME_HINT_SPEAKER && kind <= SCHEME_HINT_SPEAKER + 3) return german ? "Lautstärke" : "Volume";
  switch (kind) {
    case SCHEME_HINT_BACK:
    case SCHEME_HINT_EARLIER: return german ? "Zurück" : "Back";
    case SCHEME_HINT_ZOOM: return "Zoom";
    case SCHEME_HINT_PAUSE: return "Pause";
    case SCHEME_HINT_PLAY: return german ? "Abspielen" : "Play";
    case SCHEME_HINT_DELETE: return german ? "Timer löschen" : "Delete timer";
    case SCHEME_HINT_TEXT: return german ? "Text zeigen" : "Show text";
    case SCHEME_HINT_CUT: return german ? "Andere Ansicht" : "Other view";
    case SCHEME_HINT_CANCEL: return german ? "Abbrechen" : "Cancel";
    default: return german ? "Weiter" : "Next";
  }
}

// A context row's label; CTX_FEATURE rows come from the view itself
inline const char* schemeContextLabel(const ButtonJobs& j, const ContextItem& item, bool german) {
  switch (item.row) {
    case CTX_PRINT: return german ? "Drucken" : "Print";
    case CTX_COLOURS: return german ? "Farbige Noten" : "Coloured notes";
    case CTX_TEXT: return german ? "Text zeigen" : "Show text";
    case CTX_OTHER_JOB:
      if (german && j.otherDe) return j.otherDe;
      if (!german && j.otherEn) return j.otherEn;
      return schemeKindLabel(item.kind, german);
    default: return "";
  }
}

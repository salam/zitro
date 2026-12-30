// Host tests for read-aloud at Azure Speech (tts_core.h). Run: tests/tts/run.sh
// Voice names follow Microsoft's voice list (language-support?tabs=tts, checked 2026-11-15).
#include <algorithm>
#include <cstdio>
#include <string>
#include <vector>
#include "../../sketch/sketch_jan12a/tts_core.h"

static int failures = 0, checks = 0;
#define CHECK(c) do { checks++; if (!(c)) { failures++; fprintf(stderr, "  FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

static bool has(const std::string& s, const char* part) { return s.find(part) != std::string::npos; }

// A connection that hands out its bytes in the given pieces: one read never crosses a piece, and between two pieces
// nothing is there for gapMs. At the end the server closes, or (hangs) stays connected and silent.
struct FakeClient {
  std::vector<std::string> pieces;
  unsigned long gapMs = 0;
  bool hangs = false;
  unsigned long now = 0, quietUntil = 0;
  size_t piece = 0, pos = 0;

  int read(uint8_t* buf, size_t n) {
    if (piece >= pieces.size() || now < quietUntil) return -1;
    const std::string& p = pieces[piece];
    n = std::min(n, p.size() - pos);
    memcpy(buf, p.data() + pos, n);
    pos += n;
    if (pos == p.size()) { piece++; pos = 0; quietUntil = now + gapMs; }
    return (int)n;
  }
  bool connected() const { return hangs || piece < pieces.size(); }
  int available() const { return piece < pieces.size() && now >= quietUntil ? 1 : 0; }
};

static std::string pcm(size_t n) {
  std::string s(n, 0);
  for (size_t i = 0; i < n; i++) s[i] = (char)(i * 31 + i / 251);  // Holds every byte value, "\r\n" too
  return s;
}
static std::string chunk(const std::string& data) {
  char head[16];
  snprintf(head, sizeof(head), "%zx\r\n", data.size());
  return head + data + "\r\n";
}
static std::vector<std::string> cutInto(const std::string& s, size_t n) {
  std::vector<std::string> out;
  for (size_t i = 0; i < s.size(); i += n) out.push_back(s.substr(i, n));
  return out;
}
// Reads the whole response and returns the audio
static std::string readBody(FakeClient& c, size_t cap, bool chunked, long length, TtsBody::State& state) {
  std::vector<uint8_t> buf(cap);
  TtsBody body(buf.data(), cap, chunked, length);
  state = ttsReadBody(c, body, [&] { return c.now; }, [&] { c.now++; });
  return std::string((const char*)buf.data(), body.size());
}

static void testBody() {
  TtsBody::State st;
  const size_t cap = 30 * TTS_BYTES_PER_SECOND;

  // Issue #79: 12 s of speech arrive whole, not only the first 4 s
  const std::string speech = pcm(12 * TTS_BYTES_PER_SECOND);
  std::string sent;
  for (const std::string& p : cutInto(speech, 8192)) sent += chunk(p);
  sent += "0\r\n\r\n";
  { FakeClient c{{cutInto(sent, 1370)}}; CHECK(readBody(c, cap, true, -1, st) == speech); CHECK(st == TtsBody::COMPLETE); }
  { FakeClient c{{cutInto(speech, 1370)}}; CHECK(readBody(c, cap, false, (long)speech.size(), st) == speech); CHECK(st == TtsBody::COMPLETE); }
  // No length and no chunks: the end is where the server closes
  { FakeClient c{{cutInto(speech, 1370)}}; CHECK(readBody(c, cap, false, -1, st) == speech); CHECK(st == TtsBody::COMPLETE); }

  // One chunk of more than 100,000 bytes
  { FakeClient c{{cutInto(chunk(speech) + "0\r\n\r\n", 1370)}}; CHECK(readBody(c, cap, true, -1, st) == speech); CHECK(st == TtsBody::COMPLETE); }

  // Chunk sizes and line ends torn apart by a slow network, 200 ms between two bytes
  {
    const std::string tiny = pcm(300);
    FakeClient c{cutInto(chunk(tiny.substr(0, 291)) + chunk(tiny.substr(291)) + "0\r\n\r\n", 1), 200};
    CHECK(readBody(c, cap, true, -1, st) == tiny);
    CHECK(st == TtsBody::COMPLETE);
  }
  // Chunk sizes in capitals, with an extension
  { FakeClient c{{"A;name=x\r\n0123456789\r\n0\r\n\r\n"}}; CHECK(readBody(c, cap, true, -1, st) == "0123456789"); CHECK(st == TtsBody::COMPLETE); }

  // Longer than the buffer: full, and no byte of the rest is taken for a chunk size
  { FakeClient c{{cutInto(sent, 1370)}}; CHECK(readBody(c, 100001, true, -1, st) == speech.substr(0, 100001)); CHECK(st == TtsBody::CUT); }
  { FakeClient c{{cutInto(speech, 1370)}}; CHECK(readBody(c, 100000, false, (long)speech.size(), st) == speech.substr(0, 100000)); CHECK(st == TtsBody::CUT); }
  // Exactly full is not cut
  { FakeClient c{{cutInto(sent, 1370)}}; CHECK(readBody(c, speech.size(), true, -1, st) == speech); CHECK(st == TtsBody::COMPLETE); }
  { FakeClient c{{speech}}; CHECK(readBody(c, speech.size(), false, (long)speech.size(), st) == speech); CHECK(st == TtsBody::COMPLETE); }

  // The server goes quiet in the middle of a chunk: what came is kept, and the wait ends
  {
    FakeClient c{{chunk(speech).substr(0, 5000)}, 0, true};
    CHECK(readBody(c, cap, true, -1, st).size() > 4900);
    CHECK(st == TtsBody::READING);
    CHECK(c.now >= TTS_STALL_MS && c.now < TTS_STALL_MS + 1000);
  }
  // Pauses shorter than that are waited for
  { FakeClient c{cutInto(sent, 100000), TTS_STALL_MS - 1000}; CHECK(readBody(c, cap, true, -1, st) == speech); CHECK(st == TtsBody::COMPLETE); }
  // The connection breaks: with chunks or a length that's noticed
  { FakeClient c{{chunk(speech).substr(0, 5000)}}; readBody(c, cap, true, -1, st); CHECK(st == TtsBody::READING); }
  { FakeClient c{{speech.substr(0, 5000)}}; readBody(c, cap, false, 9000, st); CHECK(st == TtsBody::READING); }
  // Not a chunk size
  { FakeClient c{{"hello\r\n1234"}}; CHECK(readBody(c, cap, true, -1, st).empty()); CHECK(st == TtsBody::BROKEN); }
  { FakeClient c{{"FFFFFFFFFF\r\n1234"}}; CHECK(readBody(c, cap, true, -1, st).empty()); CHECK(st == TtsBody::BROKEN); }
  { FakeClient c{{""}}; CHECK(readBody(c, cap, false, 0, st).empty()); CHECK(st == TtsBody::COMPLETE); }

  // How much memory: 30 s when the length isn't known, less when that isn't free, never an odd number of bytes
  const size_t MB = 1024 * 1024;
  CHECK(ttsBufferBytes(-1, 7 * MB) == 30 * TTS_BYTES_PER_SECOND);
  CHECK(ttsBufferBytes(-1, 1800000) == 30 * TTS_BYTES_PER_SECOND);  // Plus2 with nothing else in PSRAM
  CHECK(ttsBufferBytes(-1, 1000001) == ((1000001 - TTS_MEMORY_RESERVE) & ~(size_t)1));
  CHECK(ttsBufferBytes(-1, 1000001) > 12 * TTS_BYTES_PER_SECOND);  // Still room for a normal answer
  CHECK(ttsBufferBytes(-1, TTS_MEMORY_RESERVE) == 0);
  CHECK(ttsBufferBytes(-1, 0) == 0);
  CHECK(ttsBufferBytes(480000, 7 * MB) == 480000);
  CHECK(ttsBufferBytes(480001, 7 * MB) == 480002);
  CHECK(ttsBufferBytes(4000000, 7 * MB) == 4000000);  // A known length may be longer than 30 s
  CHECK(ttsBufferBytes(4000000, 1 * MB) == 1 * MB - TTS_MEMORY_RESERVE);
}

int main() {
  testBody();

  // Regions end up in the host name
  CHECK(ttsValidAzureRegion("switzerlandnorth"));
  CHECK(ttsValidAzureRegion("westeurope"));
  CHECK(ttsValidAzureRegion("westus2"));
  CHECK(!ttsValidAzureRegion(""));
  CHECK(!ttsValidAzureRegion(nullptr));
  CHECK(!ttsValidAzureRegion("SwitzerlandNorth"));
  CHECK(!ttsValidAzureRegion("evil.example.com/"));
  CHECK(!ttsValidAzureRegion("switzerland north"));
  CHECK(!ttsValidAzureRegion("abcdefghijklmnopqrstuvwxyz0123456"));  // 33 characters

  // Voices end up in the SSML
  CHECK(ttsValidAzureVoice("de-CH-LeniNeural"));
  CHECK(ttsValidAzureVoice("de-DE-SeraphinaMultilingualNeural"));
  CHECK(ttsValidAzureVoice("de-DE-Seraphina:DragonHDLatestNeural"));
  CHECK(!ttsValidAzureVoice("de-CH-Leni'/><x"));
  CHECK(!ttsValidAzureVoice("de CH"));
  CHECK(!ttsValidAzureVoice(""));
  CHECK(!ttsValidAzureVoice(nullptr));
  CHECK(!ttsValidAzureVoice(std::string(65, 'a').c_str()));

  // Escaping: the answer can hold anything the AI wrote
  CHECK(ttsXmlEscape("Tom & Jerry <3 \"Hi\" it's") == "Tom &amp; Jerry &lt;3 &quot;Hi&quot; it&apos;s");
  CHECK(ttsXmlEscape("Grüezi, wie gäht's?") == "Grüezi, wie gäht&apos;s?");  // UTF-8 stays as it is
  CHECK(ttsXmlEscape("a\x01" "b\nc") == "a b\nc");
  CHECK(ttsXmlEscape(nullptr) == "");

  // Voice choice
  CHECK(ttsAzureVoice(TTS_STYLE_ANSWER, "nova", "") == AZURE_TTS_DEFAULT_VOICE);
  CHECK(ttsAzureVoice(TTS_STYLE_ANSWER, "nova", "de-CH-JanNeural") == "de-CH-JanNeural");
  CHECK(ttsAzureVoice(TTS_STYLE_ANSWER, "nova", "bad voice'") == AZURE_TTS_DEFAULT_VOICE);
  CHECK(ttsAzureVoice(TTS_STYLE_ENGLISH, "nova", "de-CH-JanNeural") == "en-GB-AdaMultilingualNeural");
  CHECK(ttsAzureVoice(TTS_STYLE_ENGLISH, "onyx", "") == "en-US-DavisMultilingualNeural");
  CHECK(ttsAzureVoice(TTS_STYLE_ENGLISH_SLOW, "nova", "") == "en-GB-AdaMultilingualNeural");
  CHECK(ttsAzureVoice(TTS_STYLE_ENGLISH, "unknown", "") == "en-GB-AdaMultilingualNeural");
  CHECK(ttsAzureVoice(TTS_STYLE_ENGLISH, nullptr, "") == "en-GB-AdaMultilingualNeural");
  // Every shop voice (shop_core.h) gets its own multilingual English voice, none of them "Turbo"
  const char* shopVoices[] = {"alloy", "ash", "ballad", "coral", "echo", "fable", "nova",
                              "onyx",  "sage", "shimmer", "verse", "marin", "cedar"};
  for (const char* v : shopVoices) {
    const std::string az = ttsAzureEnglishVoice(v);
    CHECK(ttsValidAzureVoice(az.c_str()));
    CHECK(ttsMultilingualVoice(az.c_str()));
    CHECK(!has(az, "Turbo"));
  }
  CHECK(std::string(ttsAzureFallbackVoice(TTS_STYLE_ANSWER)) == "de-CH-LeniNeural");
  CHECK(std::string(ttsAzureFallbackVoice(TTS_STYLE_ENGLISH)) == "en-GB-SoniaNeural");
  CHECK(std::string(ttsAzureFallbackVoice(TTS_STYLE_ENGLISH_SLOW)) == "en-GB-SoniaNeural");
  CHECK(std::string(ttsAzureFallbackVoice(TTS_STYLE_GERMAN)) == "de-CH-LeniNeural");
  // German words keep the family's voice
  CHECK(ttsAzureVoice(TTS_STYLE_GERMAN, "nova", "") == AZURE_TTS_DEFAULT_VOICE);
  CHECK(ttsAzureVoice(TTS_STYLE_GERMAN, "nova", "de-CH-LeniNeural") == "de-CH-LeniNeural");

  // SSML for an answer: the voice's locale, no forced language, a little slower
  std::string s = ttsAzureSsml("Der Himmel ist blau & schön.", AZURE_TTS_DEFAULT_VOICE, TTS_STYLE_ANSWER);
  CHECK(s == "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='de-DE'>"
             "<voice name='de-DE-SeraphinaMultilingualNeural'><prosody rate='-5%'>"
             "Der Himmel ist blau &amp; schön.</prosody></voice></speak>");
  CHECK(!has(s, "<lang"));
  // English practice on a multilingual voice: British accent, slower
  s = ttsAzureSsml("apple", "en-GB-AdaMultilingualNeural", TTS_STYLE_ENGLISH);
  CHECK(has(s, "xml:lang='en-GB'><voice name='en-GB-AdaMultilingualNeural'><lang xml:lang='en-GB'><prosody rate='-10%'>apple</prosody></lang>"));
  s = ttsAzureSsml("two apples", "en-US-DavisMultilingualNeural", TTS_STYLE_ENGLISH_SLOW);
  CHECK(has(s, "xml:lang='en-US'>") && has(s, "<lang xml:lang='en-GB'><prosody rate='-20%'>"));
  // Plain voices can't take <lang>: the fallback never gets it
  s = ttsAzureSsml("apple", "en-GB-SoniaNeural", TTS_STYLE_ENGLISH);
  CHECK(!has(s, "<lang") && has(s, "xml:lang='en-GB'") && has(s, "rate='-10%'"));
  // German words on a multilingual voice: German for sure ("Hand" alone could pass for English)
  s = ttsAzureSsml("Hand", AZURE_TTS_DEFAULT_VOICE, TTS_STYLE_GERMAN);
  CHECK(has(s, "<lang xml:lang='de-DE'><prosody rate='-10%'>Hand</prosody></lang>"));
  s = ttsAzureSsml("Hand", "de-CH-LeniNeural", TTS_STYLE_GERMAN);
  CHECK(!has(s, "<lang") && has(s, "rate='-10%'>Hand<"));
  s = ttsAzureSsml("Hallo", "de-CH-LeniNeural", TTS_STYLE_ANSWER);
  CHECK(has(s, "xml:lang='de-CH'") && has(s, "<voice name='de-CH-LeniNeural'>"));

  // Response headers in any capitalisation
  std::string v;
  CHECK(ttsHeaderValue("Content-Length: 48000\r", "Content-Length", v) && v == "48000");
  CHECK(ttsHeaderValue("content-length:48000", "Content-Length", v) && v == "48000");
  CHECK(ttsHeaderValue("TRANSFER-ENCODING: chunked\r", "Transfer-Encoding", v) && v == "chunked");
  CHECK(!ttsHeaderValue("Content-Type: audio/x-wav", "Content-Length", v) && v.empty());
  CHECK(!ttsHeaderValue("Content-Lengthy: 5", "Content-Length", v));
  CHECK(!ttsHeaderValue("", "Content-Length", v));
  CHECK(!ttsHeaderValue(nullptr, "Content-Length", v));

  printf("%d checks, %d failures\n", checks, failures);
  return failures ? 1 : 0;
}

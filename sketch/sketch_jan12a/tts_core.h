// Pure logic of read-aloud: receiving the audio (OpenAI and Azure, at the end of this file), and Microsoft Azure
// Speech (region of the family's choice, Switzerland North by default): voice choice, SSML and checks of what the
// setup page stores. Plain C++, tested on the host: tests/tts/run.sh
//
// POST https://{region}.tts.speech.microsoft.com/cognitiveservices/v1
//   Ocp-Apim-Subscription-Key, Content-Type: application/ssml+xml, User-Agent (required),
//   X-Microsoft-OutputFormat: raw-24khz-16bit-mono-pcm -> the same raw PCM that OpenAI's "pcm" sends, so the
//   player stays as it is. Azure processes the speech in the resource's region.
// Voices: learn.microsoft.com/azure/ai-services/speech-service/language-support?tabs=tts (checked 2026-11-15).
// Multilingual voices read German, English and other languages and detect the language themselves.
#pragma once

#include <ctype.h>
#include <stdint.h>
#include <string.h>
#include <string>

#define AZURE_TTS_DEFAULT_REGION "switzerlandnorth"
#define AZURE_TTS_DEFAULT_VOICE  "de-DE-SeraphinaMultilingualNeural"
#define AZURE_TTS_FORMAT         "raw-24khz-16bit-mono-pcm"

// What is being read: an answer in the language of the question, or English for a child learning it
enum TtsStyle : uint8_t {
  TTS_STYLE_ANSWER,        // the answer, any language
  TTS_STYLE_ENGLISH,       // English words (vocabulary trainer), British accent, a little slower
  TTS_STYLE_ENGLISH_SLOW,  // English, very slowly (shop game hints)
  TTS_STYLE_GERMAN,        // German words (vocabulary trainer): "Hand" or "Arm" alone could pass for English
};

// The region goes into the host name: lowercase letters and digits only
inline bool ttsValidAzureRegion(const char* region) {
  if (!region || !region[0] || strlen(region) > 32) return false;
  for (const char* p = region; *p; p++) {
    if (!islower((unsigned char)*p) && !isdigit((unsigned char)*p)) return false;
  }
  return true;
}

// The voice goes into the SSML: letters, digits, '-' and ':' (HD voices), like "de-CH-LeniNeural"
inline bool ttsValidAzureVoice(const char* voice) {
  if (!voice || strlen(voice) < 5 || strlen(voice) > 64) return false;
  for (const char* p = voice; *p; p++) {
    if (!isalnum((unsigned char)*p) && *p != '-' && *p != ':') return false;
  }
  return true;
}

inline bool ttsMultilingualVoice(const char* voice) { return voice && strstr(voice, "Multilingual") != nullptr; }

// Text inside SSML
inline std::string ttsXmlEscape(const char* text) {
  std::string out;
  for (const char* p = text ? text : ""; *p; p++) {
    switch (*p) {
      case '&': out += "&amp;"; break;
      case '<': out += "&lt;"; break;
      case '>': out += "&gt;"; break;
      case '"': out += "&quot;"; break;
      case '\'': out += "&apos;"; break;
      default:
        // Control characters are not allowed in XML 1.0, except tab and line breaks
        if ((unsigned char)*p < 0x20 && *p != '\t' && *p != '\n' && *p != '\r') out += ' ';
        else out += *p;
    }
  }
  return out;
}

// Speaking rate in percent: a little slower for children. Kept small, so answers don't drag.
inline int ttsAzureRate(TtsStyle style) {
  switch (style) {
    case TTS_STYLE_ENGLISH:
    case TTS_STYLE_GERMAN: return -10;
    case TTS_STYLE_ENGLISH_SLOW: return -20;
    default: return -5;
  }
}

// English voices for the people in the shop game, by the OpenAI voice name they have there (shop_core.h).
// Only standard multilingual voices: Switzerland North has no Azure OpenAI ("Turbo") voices.
inline const char* ttsAzureEnglishVoice(const char* openaiVoice) {
  static const char* const map[][2] = {
      {"alloy", "en-US-AvaMultilingualNeural"},      {"ash", "en-US-AndrewMultilingualNeural"},
      {"ballad", "en-US-BrianMultilingualNeural"},   {"coral", "en-US-EmmaMultilingualNeural"},
      {"echo", "en-US-AdamMultilingualNeural"},      {"fable", "en-GB-OllieMultilingualNeural"},
      {"nova", "en-GB-AdaMultilingualNeural"},       {"onyx", "en-US-DavisMultilingualNeural"},
      {"sage", "en-US-AmandaMultilingualNeural"},    {"shimmer", "en-US-PhoebeMultilingualNeural"},
      {"verse", "en-US-ChristopherMultilingualNeural"}, {"marin", "en-US-CoraMultilingualNeural"},
      {"cedar", "en-US-SerenaMultilingualNeural"},
  };
  for (const auto& m : map) {
    if (openaiVoice && strcmp(openaiVoice, m[0]) == 0) return m[1];
  }
  return "en-GB-AdaMultilingualNeural";
}

inline bool ttsEnglishStyle(TtsStyle style) { return style == TTS_STYLE_ENGLISH || style == TTS_STYLE_ENGLISH_SLOW; }

// The voice for one request: the family's voice for answers and German words, an English voice for English
inline std::string ttsAzureVoice(TtsStyle style, const char* openaiVoice, const char* familyVoice) {
  if (ttsEnglishStyle(style)) return ttsAzureEnglishVoice(openaiVoice);
  return ttsValidAzureVoice(familyVoice) ? familyVoice : AZURE_TTS_DEFAULT_VOICE;
}

// Plain voices that every region with neural voices has: the second try when Azure refuses a voice (HTTP 400)
inline const char* ttsAzureFallbackVoice(TtsStyle style) {
  return ttsEnglishStyle(style) ? "en-GB-SoniaNeural" : "de-CH-LeniNeural";
}

// The SSML document. On multilingual voices, English practice asks for a British accent and German words for
// German; answers leave the language to the voice, which hears it from the text. Plain voices can't take
// <lang>. <lang> may hold <prosody> (Azure's SSML reference), not the other way round.
inline std::string ttsAzureSsml(const char* text, const std::string& voice, TtsStyle style) {
  std::string locale = voice.size() >= 5 && voice[2] == '-' ? voice.substr(0, 5) : std::string("de-DE");
  const char* lang = !ttsMultilingualVoice(voice.c_str()) ? nullptr
                     : ttsEnglishStyle(style)             ? "en-GB"
                     : style == TTS_STYLE_GERMAN          ? "de-DE"
                                                          : nullptr;
  std::string s = "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='" + locale + "'>";
  s += "<voice name='" + voice + "'>";
  if (lang) s += std::string("<lang xml:lang='") + lang + "'>";
  s += "<prosody rate='" + std::to_string(ttsAzureRate(style)) + "%'>";
  s += ttsXmlEscape(text);
  s += "</prosody>";
  if (lang) s += "</lang>";
  s += "</voice></speak>";
  return s;
}

// One response header line, any capitalisation: "Content-Length: 123" -> value "123"
inline bool ttsHeaderValue(const char* line, const char* name, std::string& value) {
  value.clear();
  if (!line || !name) return false;
  const size_t n = strlen(name);
  for (size_t i = 0; i < n; i++) {
    if (!line[i] || tolower((unsigned char)line[i]) != tolower((unsigned char)name[i])) return false;
  }
  if (line[n] != ':') return false;
  const char* v = line + n + 1;
  while (*v == ' ' || *v == '\t') v++;
  value = v;
  while (!value.empty() && (value.back() == '\r' || value.back() == '\n' || value.back() == ' ')) value.pop_back();
  return true;
}

// ---- Receiving the audio: raw 16-bit PCM, 24 kHz, mono ----

#define TTS_BYTES_PER_SECOND 48000
// Room for audio of unknown length (both services send chunks). An answer has at most 20 words, about 10 s
#define TTS_MAX_SECONDS 30
#define TTS_MEMORY_RESERVE 131072  // Left free for everything else while Zitro speaks
#define TTS_STALL_MS 15000         // Nothing received for this long: play what's there

// Bytes to reserve for one answer. contentLength: from the headers, -1 when unknown. largestFree: the largest free
// block of PSRAM. The Plus2 has 2 MB in all, so with a picture loaded it can be less than TTS_MAX_SECONDS.
inline size_t ttsBufferBytes(long contentLength, size_t largestFree) {
  size_t want = contentLength >= 0 ? (size_t)contentLength + (contentLength & 1)
                                   : (size_t)TTS_MAX_SECONDS * TTS_BYTES_PER_SECOND;
  const size_t room = largestFree > TTS_MEMORY_RESERVE ? largestFree - TTS_MEMORY_RESERVE : 0;
  if (want > room) want = room;
  return want & ~(size_t)1;
}

// Takes a response body in pieces of any size and puts the audio in buf. Knows all three framings: chunks, a
// Content-Length, or neither (then the end is where the server closes).
class TtsBody {
 public:
  enum State : uint8_t { READING, COMPLETE, CUT /* longer than the buffer */, BROKEN /* not a chunk size */ };

  TtsBody(uint8_t* buffer, size_t capacity, bool chunked, long contentLength)
      : buf(buffer), cap(capacity), chunks(chunked), endless(!chunked && contentLength < 0),
        left(!chunked && contentLength > 0 ? contentLength : 0) {
    if (!chunked && contentLength == 0) st = COMPLETE;
  }

  void feed(const uint8_t* data, size_t n) {
    while (n > 0 && st == READING) {
      if (chunks && left == 0) {
        header((char)*data);
        data++;
        n--;
        continue;
      }
      size_t take = endless || n < left ? n : left;
      const bool full = take > cap - used;
      if (full) take = cap - used;
      memcpy(buf + used, data, take);
      used += take;
      data += take;
      n -= take;
      if (full) {
        st = CUT;
      } else if (!endless) {
        left -= take;
        if (left == 0 && !chunks) st = COMPLETE;
      }
    }
  }
  // The server closed the connection
  void closed() { if (st == READING && endless) st = COMPLETE; }

  State state() const { return st; }
  size_t size() const { return used; }

 private:
  // One character of "1f40;extension\r\n". The line end after a chunk's data reads as an empty line.
  void header(char c) {
    if (c == '\n') {
      if (digits > 0) {
        left = value;
        if (left == 0) st = COMPLETE;
      }
      value = 0;
      digits = 0;
      extension = false;
    } else if (c == ';') {
      extension = true;
    } else if (!extension && c != '\r' && c != ' ') {
      const int d = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
      if (d < 0 || ++digits > 7) st = BROKEN;
      else value = value * 16 + d;
    }
  }

  uint8_t* buf;
  size_t cap, used = 0;
  bool chunks, endless;
  size_t left;  // Bytes still to come in this chunk, or in the whole body
  size_t value = 0;
  int digits = 0;
  bool extension = false;
  State st = READING;
};

// Reads until the body ends, the buffer is full, the connection breaks or nothing comes for TTS_STALL_MS.
// READING in the result means that the end is missing. now: milliseconds, wait: called when nothing is there.
template <class Client, class Now, class Wait>
TtsBody::State ttsReadBody(Client& client, TtsBody& body, Now now, Wait wait) {
  uint8_t piece[1024];
  unsigned long lastData = now();
  while (body.state() == TtsBody::READING) {
    const int n = client.read(piece, sizeof(piece));
    if (n > 0) {
      body.feed(piece, n);
      lastData = now();
    } else if (!client.connected() && !client.available()) {
      body.closed();
      break;
    } else if (now() - lastData > TTS_STALL_MS) {
      break;
    } else {
      wait();
    }
  }
  return body.state();
}

# Server Certificate Check Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Both sticks send keys, voice and questions only to servers whose certificate checks out.

**Architecture:** `tls_trust.ino` attaches the ESP32 core's root bundle to a client and says whether a failed connection was an untrusted server. The decision itself is pure code in `tls_core.h` with host tests. Every place that calls `setInsecure()` today calls `trustPublicServers()` instead.

**Tech Stack:** Arduino, esp32 core 3.3.6 (`NetworkClientSecure`, mbedTLS 3.6.5), C++17 host tests.

**Spec:** `docs/superpowers/specs/2026-12-28-server-certificate-check-design.md`

## Global Constraints

- Branch `feature/server-check`, from origin/main 238b769. Line numbers below refer to that commit. Never publish from local `master` (leaked key in its history).
- Works on M5StickC Plus2 and StickS3. `./verify.sh` passes for both after every task.
- `setInsecure` never comes back, not even behind a debug command.
- Error constant: `TLS_UNTRUSTED_ERROR` = `"TLS untrusted"`. Translate only for display.
- Message, exactly: DE `"Verbindung\nnicht sicher.\nAnderes WLAN\nprobieren."`, EN `"Connection\nnot secure.\nTry another\nWiFi."`
- Never log keys. No eFuse writes.
- The sticks are shared with other sessions: ask before flashing (memory: shared-stick-between-sessions).
- Commit steps and any push need the user's go-ahead. Commit trailer: `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`

## Review Focus

1. Hotel or school WiFi with a login page: "not secure" with the hint about another WiFi, not "Nicht verstanden." → Task 2, step 6
2. Low memory or a timeout during the handshake: must not be called "not secure" → Task 1, step 1
3. First start, clock not set: must connect → Task 1, step 6
4. Own AI server with a self-made certificate: refused with the message, key not sent → Task 2, step 6
5. Slow handshake inside a short deadline (5 s for the home town, 10 s for lookups): lookups still arrive → Task 4, step 3

---

### Task 1: The check itself, proven on a stick

**Files:**
- Create: `sketch/sketch_jan12a/tls_core.h`, `sketch/sketch_jan12a/tls_trust.h`, `sketch/sketch_jan12a/tls_trust.ino`
- Create: `tests/tls/test_tls.cpp`, `tests/tls/run.sh` (copy the pattern of `tests/care/run.sh`)
- Modify: `sketch/sketch_jan12a/sketch_jan12a.ino` (include), `sketch/sketch_jan12a/screenshot_tour.ino` (~398, serial commands)

**Interfaces, produced:**
- `tls_core.h`: `enum TlsResult : uint8_t { TLS_OK, TLS_UNREACHABLE, TLS_UNTRUSTED };` and `inline TlsResult tlsClassify(bool connected, int mbedError);`
- `tls_trust.h`: `#define TLS_UNTRUSTED_ERROR "TLS untrusted"`, `void trustPublicServers(WiFiClientSecure& client);`, `bool serverUntrusted(WiFiClientSecure& client);` (call after a failed connect or request; logs host-free `TLS: server not trusted (-0x....)`), `void showServerUntrusted();` (draws the message, waits 3 s), `extern bool tlsForceUntrusted;`

- [ ] **Step 1: Write the failing test**

```cpp
CHECK(tlsClassify(true, 0) == TLS_OK);
CHECK(tlsClassify(false, -0x2700) == TLS_UNTRUSTED);    // X509 verify failed
CHECK(tlsClassify(false, -0x3000) == TLS_UNTRUSTED);    // X509 fatal, expected from the bundle: confirm in step 6
CHECK(tlsClassify(false, -0x7A00) == TLS_UNTRUSTED);    // bad certificate
CHECK(tlsClassify(false, -0x2880) == TLS_UNREACHABLE);  // X509 out of memory
CHECK(tlsClassify(false, -0x7F00) == TLS_UNREACHABLE);  // SSL out of memory
CHECK(tlsClassify(false, -0x6800) == TLS_UNREACHABLE);  // timeout
CHECK(tlsClassify(false, -0x7280) == TLS_UNREACHABLE);  // connection closed
CHECK(tlsClassify(false, -1) == TLS_UNREACHABLE);
CHECK(tlsClassify(false, 0) == TLS_UNREACHABLE);
```

- [ ] **Step 2:** Run `tests/run_all.sh tls`. Expected: FAIL, `tls_core.h` not found.
- [ ] **Step 3: Implement `tls_core.h`**, no Arduino includes. Run `tests/run_all.sh tls`. Expected: `ok tls`.
- [ ] **Step 4: Implement `tls_trust.ino`.** The core has no call for its own bundle, so take it from the linker and pass both pointer and size:

```cpp
extern const uint8_t tlsBundleStart[] asm("_binary_x509_crt_bundle_start");
extern const uint8_t tlsBundleEnd[] asm("_binary_x509_crt_bundle_end");
// client.setCACertBundle(tlsBundleStart, tlsBundleEnd - tlsBundleStart);
```

  `serverUntrusted` reads the code with `client.lastError(buf, size)`. With `tlsForceUntrusted`, `trustPublicServers` calls `setCACert()` with a self-made root instead. Make that root once with `openssl req -x509`, paste the certificate, delete its key.
- [ ] **Step 5: Add two serial commands.** `tls <host>` connects to port 443 with `trustPublicServers`, sends nothing, and prints one line: `tls <host> result=<ok|unreachable|untrusted> error=<hex> ms=<n> minheap=<n> stack=<n>` (`ESP.getMinFreeHeap()`, `uxTaskGetStackHighWaterMark(nullptr)`). `tlsfail 0|1` sets `tlsForceUntrusted`, in RAM only. Run `./verify.sh`; note the firmware size of both sticks before and after.
- [ ] **Step 6: Gate on one real stick.** Send `tls <host>`, the first one right after a cold start before the clock is set:

| Host | Expected |
|---|---|
| api.openai.com, api.anthropic.com, api.infomaniak.com, zitro.spot, en.wikipedia.org, upload.wikimedia.org, api.wolframalpha.com, www.wolframalpha.com, public6.wolframalpha.com, pubchem.ncbi.nlm.nih.gov, switzerlandnorth.tts.speech.microsoft.com, sha256.badssl.com | ok |
| untrusted-root.badssl.com, wrong.host.badssl.com | untrusted |
| does-not-exist.zitro.spot | unreachable |
| api.openai.com after `tlsfail 1` | untrusted |

  Correct the codes in step 1 to the measured ones. **If the bundle doesn't work, stop here** and go back to the user with the fallback from the spec. No other file changes before this gate passes.
- [ ] **Step 7:** Commit `Add a certificate check for public servers`.

### Task 2: The question path

**Files:**
- Modify: `sketch/sketch_jan12a/ai_provider.ino:168-195` (`aiChat`)
- Modify: `sketch/sketch_jan12a/sketch_jan12a.ino:3349` (`pollInfomaniakTranscript`), `:3398` (`transcribeSamples`), `:5397-5412` (`askGPT`), `:9412` (voice question)
- Modify: `sketch/sketch_jan12a/shop.ino:293`, `sketch/sketch_jan12a/vocab.ino:883`

**Interfaces, consumed:** all of `tls_trust.h`. **Produced:** `ChatResult.error` and the `error` of `transcribeSamples` are `TLS_UNTRUSTED_ERROR` when the server is untrusted.

- [ ] **Step 1: `aiChat`.** Replace `setInsecure`. After `httpCode < 0`, check `serverUntrusted(client)` before the reconnect: if true, set the error and return, no second attempt.
- [ ] **Step 2: Speech to text.** The same in `transcribeSamples` after the failed connect. In `pollInfomaniakTranscript`, `code <= 0` with an untrusted server ends the loop at once instead of trying for 30 s.
- [ ] **Step 3: The voice question.** `transcribeAudio()` returns its error as if it were the question. Compare with `TLS_UNTRUSTED_ERROR` before the filter at line 9414, set `lastVoiceOutcome = GUIDE_VOICE_BLOCKED`, call `showServerUntrusted()`, draw `MAIN_QUESTION`, return. Otherwise the error text would go to the AI as a question.
- [ ] **Step 4: `askGPT`** answers with the message when `chat.error == TLS_UNTRUSTED_ERROR`. **Shop and vocabulary trainer** call `showServerUntrusted()` when `transcribeSamples` returns that error, then go on as for "not heard".
- [ ] **Step 5:** `tests/run_all.sh` and `./verify.sh`. Expected: all suites pass, both sticks compile.
- [ ] **Step 6: On the stick.** Each line, German and English where a message shows:
  - A spoken question and `ask Wie hoch ist der Eiger?` → normal answer
  - `tlsfail 1`, spoken question → the message, no "Nicht verstanden.", no `AI chat ->` line in the log
  - `tlsfail 1`, `ask Wie hoch ist der Eiger?` → the message, exactly one attempt in the log, no WiFi reconnect
  - `tlsfail 1`, spoken answer in the shop game and in the vocabulary trainer → the message, then the game goes on
  - Provider "Other" with URL `https://untrusted-root.badssl.com/v1` and a made-up key → the message
  - WiFi of a phone without internet → "Connection Error", not "not secure"
- [ ] **Step 7:** Commit `Send questions only to servers that check out`.

### Task 3: Everything else, and a guard

**Files:**
- Modify: `sketch/sketch_jan12a/sketch_jan12a.ino:5519` (Wolfram picture), `:5874` (`searchWikipedia`), `:6132-6185` (`downloadImage`), `:6848` (`generateImageWithModel`), `:7515` (`generateImageWithFallback`), `:8306` (`ttsSend`)
- Modify: `sketch/sketch_jan12a/feature_wolfram.ino:43`, `sketch/sketch_jan12a/model_source.ino:25-35`
- Modify: `tests/tls/run.sh`

**Interfaces, consumed:** `trustPublicServers`, `serverUntrusted`. **Produced:** `ImageFetchResult` gains `IMAGE_FETCH_UNTRUSTED` as its last value.

- [ ] **Step 1: Write the failing guard** in `tests/tls/run.sh`. It fails when a `*.ino` or `*.h` of the sketch contains `setInsecure`, contains an `http.begin(` with one argument, or contains `setCACert(` outside `tls_trust.ino` and `model_source.ino`. Run `tests/run_all.sh tls`. Expected: FAIL, naming the remaining places.
- [ ] **Step 2: Replace all remaining places.** In `model_source.ino`, `caCert` still wins; without one it is now `trustPublicServers`; update the comment that says "not checked". Plain `http://` for the test server stays.
- [ ] **Step 3: No retries when untrusted** in `searchWikipedia`, `downloadImage` and `generateImageWithModel`. The last returns `IMAGE_FETCH_UNTRUSTED`, so `generateImageWithFallback` doesn't try the second model.
- [ ] **Step 4: Fix `downloadImage` at line 6142.** It returns `bool`, but `IMAGE_FETCH_ERROR` there is 3 and so means true: without WiFi it reports a picture that isn't there. Return `false`, also in the untrusted branch.
- [ ] **Step 5:** `tests/run_all.sh` and `./verify.sh`. Expected: all pass, the guard included.
- [ ] **Step 6: On the stick, with `tlsfail 1` set after the answer has arrived or via the test commands:** read-aloud stays silent and the answer stays; a created picture and a Wikipedia picture leave the answer without a picture; a molecule, a Wolfram calculation and the ISS fall back as they do today without a connection. No crash, no restart.
- [ ] **Step 7:** Commit `Check the certificate on every connection`.

### Task 4: Both sticks, documents

**Files:** Modify `REQUIREMENTS.md`, `USERGUIDE.md` (line 13, "Choosing your AI", "WiFi setup"), `RELEASE_NOTES.md`

- [ ] **Step 1: REQUIREMENTS.md:** the rule, the table of the spec, the limits, `tls` and `tlsfail`, and that `customUrl` needs a certificate from a public authority.
- [ ] **Step 2: USERGUIDE.md:** what «Verbindung nicht sicher» means and what to do (log in to the hotel or school WiFi on another device doesn't help the stick: use a phone hotspot or the home WiFi); in the "Other" row, the certificate rule. **RELEASE_NOTES.md**, under the date it is built:
  `- **Zitro checks who it talks to**: your questions and your AI key only go to the real server. If something is wrong with the WiFi, Zitro tells you and sends nothing.`
- [ ] **Step 3: Full pass on Plus2 and StickS3**, results as a table in the pull request: question, read-aloud (OpenAI; Azure and Infomaniak only if a key is there, otherwise write "not tested"), created picture, Wikipedia picture, calculation with plot, molecule, ISS, world clock with an unknown town, song from the server, vocabulary list, shop game. Then the gate table of Task 1 on the second stick.
  - Passed when every handshake takes at most 3 s, every lookup arrives within its deadline, the smallest free stack during a real `ask` stays above 1024 bytes, and 20 questions in a row don't lower the free heap steadily.
- [ ] **Step 4:** `tests/run_all.sh` and `./verify.sh` once more, then commit `Document the certificate check`. Push and pull request only after the user's yes.

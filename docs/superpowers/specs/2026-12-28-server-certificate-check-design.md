# Check that the server is the real one

Approved 2026-12-28: every encrypted connection checks the server's certificate. If the check fails, neither the key
nor the question leaves the stick, and the screen says «Verbindung nicht sicher».

**Why:** today the stick encrypts, but accepts any server. Someone who controls the WiFi can pose as OpenAI and read
the AI key, the child's voice and the questions.

**Approaches**
- The list of 150 public root certificates that ships with the ESP32 core (chosen: covers every service Zitro uses
  and other AI services, and is updated with the core). Costs about 84 KB of flash; compiles and links for both sticks
- Only the few roots needed today, as text in the sketch. Smaller, but another AI service would mostly stop working,
  and so would Zitro when a service changes its root. Fallback if the list doesn't work on a real stick
- One pinned certificate per service: breaks at every renewal

**Design**
- One function, `trustPublicServers()`, replaces all ten unchecked places. The vocabulary list keeps its own, stricter
  root (ISRG Root X1)
- The check happens in the handshake, before the first byte of key or question
- "Not the real server" is told apart from "not reachable", timeout and low memory. Only the first says "not secure"
- When untrusted: no WiFi reconnect, no second attempt, no second picture model
- A serial command that makes every check fail, for testing. There is no command that turns the check off

| Connection | What the user sees when the server is untrusted |
|---|---|
| Speech to text (question, vocabulary trainer, shop game) | «Verbindung nicht sicher. Anderes WLAN probieren.» |
| AI answer | the same |
| Read-aloud | the answer stays on the screen, without voice |
| Creating a picture | the answer without a picture |
| Wikipedia, Wolfram, PubChem, zitro.spot | what happens today when they can't be reached |

The table and the second sentence of the message are Claude's call, not yet confirmed by the user.

**Limits**
- Expired certificates are not detected: the core is built without the date check. This also means a stick whose clock
  isn't set yet still connects
- Networks that open encrypted traffic (some schools and companies) and AI servers of your own with a self-made
  certificate stop working. Until now `customUrl` accepted any https server
- Not quantum-safe yet: the core speaks TLS 1.2 only
- `relay.zitro.spot` isn't live, so it couldn't be checked. It needs a certificate from a public authority

**Checked so far, on the Mac:** the servers of all services in use, plus Mistral, Groq and OpenRouter, chain to a root
in the list. Not yet tried on a stick.

**Not included:** encrypting the keys on the stick, PIN, 2FA codes, TLS 1.3.

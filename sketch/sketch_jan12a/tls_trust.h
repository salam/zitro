// Encrypted connections only to the real server: its certificate must come from one of the public authorities in
// the ESP32 core's list. Nothing here can turn the check off. Implementation: tls_trust.ino
#pragma once
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include "tls_core.h"

// Every request starts with one of these two, a second attempt on the same client too: the library forgets the root
// list whenever a connection ends, and without it no server passes. tests/tls/run.sh checks that nothing else is used.
bool httpBeginTrusted(HTTPClient& http, WiFiClientSecure& client, const String& url);
bool connectTrusted(WiFiClientSecure& client, const String& host);
// After a failed connect or request: true when the server isn't the real one. Then don't try again.
bool serverUntrusted(WiFiClientSecure& client);
// The message in the stick's language
const char* serverUntrustedText();
// Shows it for 3 s
void showServerUntrusted();
// Serial "tls <host>": checks one server and prints the result, sends nothing
void tlsProbe(const String& host);

extern bool tlsForceUntrusted;  // Serial "tlsfail 1": every check fails (not the vocabulary list's: it has its own root)
extern int tlsDropNext;         // Serial "tlsdrop <n>": the next n requests find no server, as in a WiFi that dropped

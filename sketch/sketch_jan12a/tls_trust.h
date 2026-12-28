// Encrypted connections only to the real server: its certificate must come from one of the public authorities in
// the ESP32 core's list. Nothing here can turn the check off. Implementation: tls_trust.ino
#pragma once
#include <WiFiClientSecure.h>
#include "tls_core.h"

// The error text of a request that stopped here. For comparing, not for the screen: see showServerUntrusted
#define TLS_UNTRUSTED_ERROR "TLS untrusted"

// Call before every connect or http.begin(client, ...)
void trustPublicServers(WiFiClientSecure& client);
// After a failed connect or request: true when the server isn't the real one. Then don't try again.
bool serverUntrusted(WiFiClientSecure& client);
// The message in the stick's language
const char* serverUntrustedText();
// Shows it for 3 s
void showServerUntrusted();
// Serial "tls <host>": checks one server and prints the result, sends nothing
void tlsProbe(const String& host);

extern bool tlsForceUntrusted;  // Serial "tlsfail 1": every check fails

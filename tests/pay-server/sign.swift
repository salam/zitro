import CryptoKit
import Foundation
// The text is built like PayOrder.text in zitro-hw/ei/app/Sources/Pay.swift
let k = P256.Signing.PrivateKey(), t = ["zitro-pay-1", "abc", "Zitro Testkasse", "Zürcher Büüssi, 1 Platz", "1800", "chf", "1800000000"].joined(separator: "\n")
print(k.publicKey.x963Representation.base64EncodedString(), try! k.signature(for: Data(t.utf8)).derRepresentation.base64EncodedString())

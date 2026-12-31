import Carbon
import Foundation
import XCTest

final class AutoTypeHostTests: XCTestCase {
  func testModifierBitmaskMapping() {
    XCTAssertEqual(AutoTypeCodec.carbonModifiers(from: 0), 0)
    XCTAssertEqual(AutoTypeCodec.carbonModifiers(from: AutoTypeCodec.modCtrl), UInt32(controlKey))
    XCTAssertEqual(AutoTypeCodec.carbonModifiers(from: AutoTypeCodec.modAlt), UInt32(optionKey))
    XCTAssertEqual(AutoTypeCodec.carbonModifiers(from: AutoTypeCodec.modShift), UInt32(shiftKey))
    XCTAssertEqual(AutoTypeCodec.carbonModifiers(from: AutoTypeCodec.modMeta), UInt32(cmdKey))
    XCTAssertEqual(
      AutoTypeCodec.carbonModifiers(from: AutoTypeCodec.modCtrl | AutoTypeCodec.modAlt | AutoTypeCodec.modShift | AutoTypeCodec.modMeta),
      UInt32(controlKey | optionKey | shiftKey | cmdKey)
    )
  }

  func testAllHotkeyKeyWireNamesAndVirtualKeyCodes() {
    let expectedNames = (97...122).map { String(UnicodeScalar($0)) }
      + (0...9).map { "digit\($0)" }
      + ["backquote", "space"]
      + (1...12).map { "f\($0)" }

    XCTAssertEqual(AutoTypeHotkeyKey.allCases.count, 50)
    XCTAssertEqual(Set(AutoTypeHotkeyKey.allCases.map(\.rawValue)), Set(expectedNames))

    XCTAssertEqual(AutoTypeHotkeyKey.a.virtualKeyCode, UInt32(kVK_ANSI_A))
    XCTAssertEqual(AutoTypeHotkeyKey.z.virtualKeyCode, UInt32(kVK_ANSI_Z))
    XCTAssertEqual(AutoTypeHotkeyKey.digit0.virtualKeyCode, UInt32(kVK_ANSI_0))
    XCTAssertEqual(AutoTypeHotkeyKey.digit9.virtualKeyCode, UInt32(kVK_ANSI_9))
    XCTAssertEqual(AutoTypeHotkeyKey.backquote.virtualKeyCode, UInt32(kVK_ANSI_Grave))
    XCTAssertEqual(AutoTypeHotkeyKey.space.virtualKeyCode, UInt32(kVK_Space))
    XCTAssertEqual(AutoTypeHotkeyKey.f1.virtualKeyCode, UInt32(kVK_F1))
    XCTAssertEqual(AutoTypeHotkeyKey.f12.virtualKeyCode, UInt32(kVK_F12))
    XCTAssertNil(AutoTypeHotkeyKey(rawValue: "enter"))
    XCTAssertNil(AutoTypeHotkeyKey(rawValue: "A"))
    XCTAssertNil(AutoTypeHotkeyKey(rawValue: "f13"))
  }

  func testAllInputKeyWireNamesAndVirtualKeyCodes() {
    let expected: [(String, CGKeyCode?)] = [
      ("tab", CGKeyCode(kVK_Tab)),
      ("enter", CGKeyCode(kVK_Return)),
      ("space", CGKeyCode(kVK_Space)),
      ("backspace", CGKeyCode(kVK_Delete)),
      ("delete", CGKeyCode(kVK_ForwardDelete)),
      ("insert", CGKeyCode(kVK_Help)),
      ("escape", CGKeyCode(kVK_Escape)),
      ("up", CGKeyCode(kVK_UpArrow)),
      ("down", CGKeyCode(kVK_DownArrow)),
      ("left", CGKeyCode(kVK_LeftArrow)),
      ("right", CGKeyCode(kVK_RightArrow)),
      ("home", CGKeyCode(kVK_Home)),
      ("end", CGKeyCode(kVK_End)),
      ("pageUp", CGKeyCode(kVK_PageUp)),
      ("pageDown", CGKeyCode(kVK_PageDown)),
      ("f1", CGKeyCode(kVK_F1)),
      ("f2", CGKeyCode(kVK_F2)),
      ("f3", CGKeyCode(kVK_F3)),
      ("f4", CGKeyCode(kVK_F4)),
      ("f5", CGKeyCode(kVK_F5)),
      ("f6", CGKeyCode(kVK_F6)),
      ("f7", CGKeyCode(kVK_F7)),
      ("f8", CGKeyCode(kVK_F8)),
      ("f9", CGKeyCode(kVK_F9)),
      ("f10", CGKeyCode(kVK_F10)),
      ("f11", CGKeyCode(kVK_F11)),
      ("f12", CGKeyCode(kVK_F12)),
      ("f13", CGKeyCode(kVK_F13)),
      ("f14", CGKeyCode(kVK_F14)),
      ("f15", CGKeyCode(kVK_F15)),
      ("f16", CGKeyCode(kVK_F16)),
      ("clearField", nil),
    ]

    XCTAssertEqual(AutoTypeInputKey.allCases.count, expected.count)
    for (wire, code) in expected {
      let parsed = AutoTypeInputKey(rawValue: wire)
      XCTAssertNotNil(parsed, "Missing InputKey wire name: \(wire)")
      XCTAssertEqual(parsed?.virtualKeyCode, code)
    }
    XCTAssertNil(AutoTypeInputKey(rawValue: "return"))
    XCTAssertNil(AutoTypeInputKey(rawValue: "clear_field"))
    XCTAssertEqual(
      AutoTypeCodec.cgEventFlags(from: AutoTypeCodec.modCtrl | AutoTypeCodec.modShift),
      [.maskControl, .maskShift]
    )
    XCTAssertEqual(
      AutoTypeCodec.cgEventFlags(from: AutoTypeCodec.modAlt | AutoTypeCodec.modMeta),
      [.maskAlternate, .maskCommand]
    )
  }

  func testHotkeyJSONDecodingAndUnregisterRequests() {
    XCTAssertTrue(AutoTypeCodec.isUnregisterRequest(nil))
    XCTAssertTrue(AutoTypeCodec.isUnregisterRequest(""))
    XCTAssertTrue(AutoTypeCodec.isUnregisterRequest("   "))
    XCTAssertTrue(AutoTypeCodec.isUnregisterRequest("null"))
    XCTAssertFalse(AutoTypeCodec.isUnregisterRequest(#"{"modifiers":1,"key":"a"}"#))

    let valid = AutoTypeCodec.decodeHotkeyJSON(#"{"modifiers":9,"key":"a"}"#)
    XCTAssertEqual(valid, AutoTypeGlobalHotkey(modifiers: 9, key: .a))

    let invalidCases = [
      "",
      "[]",
      #"{}"#,
      #"{"modifiers":0,"key":"a"}"#,
      #"{"modifiers":16,"key":"a"}"#,
      #"{"modifiers":17,"key":"a"}"#,
      #"{"modifiers":-1,"key":"a"}"#,
      #"{"modifiers":1.5,"key":"a"}"#,
      #"{"modifiers":true,"key":"a"}"#,
      #"{"modifiers":1,"key":"unknown"}"#,
      #"{"modifiers":1,"key":"a","extra":1}"#,
    ]
    for raw in invalidCases {
      XCTAssertNil(AutoTypeCodec.decodeHotkeyJSON(raw), "Expected nil for \(raw)")
    }
  }

  func testStepsJSONDecodingUnicodeAndInvalidInputs() {
    let validJSON = #"[{"key":"clearField"},{"text":"hello 世界 🔐"},{"key":"tab"},{"delayMs":120},{"key":"enter"}]"#
    guard let steps = AutoTypeCodec.decodeStepsJSON(validJSON) else {
      return XCTFail("Expected valid steps")
    }
    XCTAssertEqual(steps.count, 5)
    XCTAssertEqual(steps[0], .key(.clearField))
    if case .text(let secret) = steps[1] {
      secret.withUnits { units in
        let decoded = String(utf16CodeUnits: units, count: units.count)
        XCTAssertEqual(decoded, "hello 世界 🔐")
        let chunks = AutoTypeCodec.utf16Chunks(of: units, maxUnits: 10)
        let reassembled = chunks.flatMap { units[$0] }
        XCTAssertEqual(reassembled, units)
        for range in chunks {
          if let last = units[range].last, range.upperBound < units.count {
            XCTAssertFalse(UTF16.isLeadSurrogate(last))
          }
        }
      }
      XCTAssertFalse(secret.description.contains("hello"))
      secret.wipe()
      secret.withUnits { XCTAssertTrue($0.allSatisfy { $0 == 0 }) }
    } else {
      XCTFail("Expected text step at index 1")
    }
    XCTAssertEqual(steps[2], .key(.tab))
    XCTAssertEqual(steps[3], .delayMs(120))
    XCTAssertEqual(steps[4], .key(.enter))

    XCTAssertEqual(AutoTypeCodec.decodeStepsJSON("[]"), [])

    let chordJSON = #"[{"key":"left","modifiers":5},{"char":"a","modifiers":1},{"key":"f16"}]"#
    XCTAssertEqual(
      AutoTypeCodec.decodeStepsJSON(chordJSON),
      [
        .modifiedKey(.left, modifiers: 5),
        .modifiedChar("a", modifiers: 1),
        .key(.f16),
      ]
    )

    let invalidCases = [
      "",
      "{}",
      #"[{}]"#,
      #"[{"text":"a","key":"tab"}]"#,
      #"[{"text":123}]"#,
      #"[{"key":"bogus"}]"#,
      #"[{"key":"tab","modifiers":0}]"#,
      #"[{"key":"tab","modifiers":16}]"#,
      #"[{"key":"clearField","modifiers":1}]"#,
      #"[{"char":"ab","modifiers":1}]"#,
      #"[{"char":"","modifiers":1}]"#,
      #"[{"char":"a"}]"#,
      #"[{"text":"a","modifiers":1}]"#,
      #"[{"delayMs":10,"modifiers":1}]"#,
      #"[{"delayMs":-1}]"#,
      #"[{"delayMs":1.2}]"#,
      #"[{"delayMs":true}]"#,
      #"[{"delayMs":4294967296}]"#,
      #"[{"unknown":1}]"#,
      #"[42]"#,
    ]
    for raw in invalidCases {
      XCTAssertNil(AutoTypeCodec.decodeStepsJSON(raw), "Expected nil for \(raw)")
    }
  }

  func testWindowHandleFormattingAndParsing() {
    XCTAssertEqual(AutoTypeCodec.formatWindowHandle(pid: 4242), "4242")
    XCTAssertEqual(AutoTypeCodec.formatWindowHandle(pid: 4242, bindingToken: 0), "4242")
    XCTAssertEqual(AutoTypeCodec.formatWindowHandle(pid: 4242, bindingToken: 7), "4242:7")
    XCTAssertEqual(
      AutoTypeCodec.parseWindowHandle("4242"),
      AutoTypeParsedWindowHandle(pid: 4242, bindingToken: nil)
    )
    XCTAssertEqual(
      AutoTypeCodec.parseWindowHandle("4242:7"),
      AutoTypeParsedWindowHandle(pid: 4242, bindingToken: 7)
    )
    for invalid in [
      "",
      "0",
      "-5",
      "123abc",
      " 123 ",
      "123:",
      ":45",
      "123:0",
      "0:1",
      "123:abc",
      "123:45:6",
    ] {
      XCTAssertNil(AutoTypeCodec.parseWindowHandle(invalid), "Expected nil for \(invalid)")
    }
  }

  func testWindowBindingStoreLifecycleAndEviction() {
    let store = AutoTypeWindowBindingStore<String>(maxEntries: 8)
    let first = store.insert(pid: 100, window: "win-1")
    XCTAssertEqual(store.lookup(pid: 100, token: first), "win-1")
    XCTAssertNil(store.lookup(pid: 101, token: first))

    var tokens: [UInt64] = [first]
    for idx in 2...9 {
      tokens.append(store.insert(pid: 100, window: "win-\(idx)"))
    }
    XCTAssertNil(store.lookup(pid: 100, token: tokens[0]))
    XCTAssertEqual(store.lookup(pid: 100, token: tokens[1]), "win-2")
    XCTAssertEqual(store.lookup(pid: 100, token: tokens[8]), "win-9")

    store.remove(token: tokens[1])
    XCTAssertNil(store.lookup(pid: 100, token: tokens[1]))

    store.clear()
    XCTAssertNil(store.lookup(pid: 100, token: tokens[8]))
  }

  func testTargetWindowFocusEvaluation() {
    XCTAssertTrue(
      AutoTypeCodec.isTargetWindowFocused(
        frontmostPID: 42,
        targetPID: 42,
        expectedWindow: "win-a",
        queryFocusedWindow: { .window("win-a") },
        windowsEqual: ==
      )
    )
    XCTAssertFalse(
      AutoTypeCodec.isTargetWindowFocused(
        frontmostPID: 42,
        targetPID: 42,
        expectedWindow: "win-a",
        queryFocusedWindow: { .window("win-b") },
        windowsEqual: ==
      )
    )
    XCTAssertFalse(
      AutoTypeCodec.isTargetWindowFocused(
        frontmostPID: 99,
        targetPID: 42,
        expectedWindow: "win-a",
        queryFocusedWindow: { .window("win-a") },
        windowsEqual: ==
      )
    )
    XCTAssertTrue(
      AutoTypeCodec.isTargetWindowFocused(
        frontmostPID: 42,
        targetPID: 42,
        expectedWindow: nil as String?,
        queryFocusedWindow: { .unavailable },
        windowsEqual: ==
      )
    )
    XCTAssertFalse(
      AutoTypeCodec.isTargetWindowFocused(
        frontmostPID: 42,
        targetPID: 42,
        expectedWindow: "win-a",
        queryFocusedWindow: { .noFocusedWindow },
        windowsEqual: ==
      )
    )
    XCTAssertFalse(
      AutoTypeCodec.isTargetWindowFocused(
        frontmostPID: 42,
        targetPID: 42,
        expectedWindow: "win-a",
        queryFocusedWindow: { .unavailable },
        windowsEqual: ==
      )
    )
  }

  func testWindowTargetJSONEncoding() throws {
    let target = AutoTypeWindowTarget(
      windowHandle: "512",
      windowTitle: "Synthetic Window",
      appId: "com.example.browser",
      appName: nil
    )
    let data = try XCTUnwrap(target.encodeJSON())
    let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(dict["windowHandle"] as? String, "512")
    XCTAssertEqual(dict["windowTitle"] as? String, "Synthetic Window")
    XCTAssertEqual(dict["appId"] as? String, "com.example.browser")
    XCTAssertTrue(dict["appName"] is NSNull)
  }

  func testAccessibilitySettingsURLTargetsPrivacyPane() throws {
    let url = try XCTUnwrap(URL(string: AutoTypeHost.accessibilitySettingsURLString))
    XCTAssertEqual(url.scheme, "x-apple.systempreferences")
    XCTAssertEqual(url.query, "Privacy_Accessibility")
  }

  func testResolveKeyCodeForAFindsValidKeyCode() {
    let code = AutoTypeHost.resolveKeyCode(forCharacter: "a", fallback: CGKeyCode(kVK_ANSI_A))
    XCTAssertLessThan(code, 128)
  }
}

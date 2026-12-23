// ctl install <path> | on | off | status
import Carbon
import Foundation

let id = "com.chaninlaw.inputmethod.YappSpike"
func find() -> TISInputSource? {
    let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
    return (TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource])?.first
}
func flag(_ s: TISInputSource, _ key: CFString) -> Bool {
    guard let p = TISGetInputSourceProperty(s, key) else { return false }
    return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(p).takeUnretainedValue())
}
func status() {
    guard let s = find() else { return print("not registered") }
    print("enabled=\(flag(s, kTISPropertyInputSourceIsEnabled)) selected=\(flag(s, kTISPropertyInputSourceIsSelected)) selectable=\(flag(s, kTISPropertyInputSourceIsSelectCapable))")
}
switch CommandLine.arguments.dropFirst().first {
case "install":
    print("register:", TISRegisterInputSource(URL(fileURLWithPath: CommandLine.arguments[2]) as CFURL))
case "on":
    guard let s = find() else { print("not registered"); exit(1) }
    print("enable:", TISEnableInputSource(s), "select:", TISSelectInputSource(s))
case "off":
    guard let s = find() else { print("not registered"); exit(0) }
    print("deselect:", TISDeselectInputSource(s), "disable:", TISDisableInputSource(s))
default: break
}
status()

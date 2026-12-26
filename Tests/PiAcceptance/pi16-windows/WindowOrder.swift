// Report on-screen window numbers and bounds for one fixture process in front-to-back order.
// Callers select browser windows or child panels by geometry.
import AppKit

guard CommandLine.arguments.count == 2, let pid = Int32(CommandLine.arguments[1]),
      let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                            kCGNullWindowID) as? [[String:Any]] else { exit(2) }
for row in rows {
    guard row[kCGWindowOwnerPID as String] as? Int32 == pid,
          let id = row[kCGWindowNumber as String] as? Int,
          let bounds = row[kCGWindowBounds as String] as? NSDictionary,
          let rect = CGRect(dictionaryRepresentation: bounds),
          rect.width >= 175, rect.height >= 50 else { continue }
    print(id, Int(rect.minX), Int(rect.minY), Int(rect.width), Int(rect.height))
}

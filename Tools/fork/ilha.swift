import Foundation
let t = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "sections"
DistributedNotificationCenter.default().postNotificationName(.init("dev.kevyn.mochi.abrirIlha"), object: t, userInfo: nil, deliverImmediately: true)

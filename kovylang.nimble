# Package

version       = "0.1.0"
author        = "xlebore3o4ka"
description   = "-"
license       = "AGPL-3.0"
srcDir        = "src"
binDir        = "bin"
bin           = @["kovy"]


# Dependencies

requires "nim >= 2.2.10"
requires "llvnim >= 1.3.0"

task myRun, "Run with the required flags":
  exec "nimble --debugger:native --stacktrace:on --linetrace:on -d:debug --passC:-D_GNU_SOURCE -d:nimNoLentIterators run -- " & commandLineParams.join(" ")
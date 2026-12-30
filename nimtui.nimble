# Package

version       = "0.4.0"
author        = "Ferik Bagas Wardana"
description   = "Immediate-mode terminal UI library for Nim (ratatui-style)"
license       = "MIT"
srcDir        = "src"

# Dependencies

requires "nim >= 2.0.0"

task gallery, "Build and run the widget gallery":
  exec "nim c -d:release --path:src -o:bin/gallery examples/gallery.nim"
  exec "./bin/gallery"

task hello, "Build and run the hello example":
  exec "nim c -d:release --path:src -o:bin/hello examples/hello.nim"
  exec "./bin/hello"

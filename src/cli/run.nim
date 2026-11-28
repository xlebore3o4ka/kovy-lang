## Execution of a compiled binary and optional cleanup.
import std/[os, osproc, strutils]
import ./build

proc builtBinaryPath*(output: string): string =
  ## Returns the path Nim actually produced. On Windows, `--out:name` may
  ## create `name.exe`.
  if fileExists(output):
    result = output
  elif fileExists(output & ".exe"):
    result = output & ".exe"
  else:
    result = output

proc removeArtifact*(path: string) =
  ## Removes a file created by `kovy`, ignoring a missing path.
  if not fileExists(path):
    return
  try:
    removeFile(path)
  except OSError as error:
    stderr.writeLine("warning: could not remove " & path & ": " &
      error.msg.splitLines()[0])

proc runBuiltBinary*(output: string, clean: bool): int =
  ## Runs the binary built at `output` and returns its exit code. With
  ## `clean`, the binary is removed after it exits.
  let binary = builtBinaryPath(output)
  try:
    let process = startProcess(absolutePath(binary),
      options = {poParentStreams})
    try:
      result = waitForExit(process)
    finally:
      close(process)
  except OSError as error:
    let reason = error.msg.splitLines()[0]
    raise newException(BuildError,
      "cannot run compiled binary '" & binary & "': " & reason)
  finally:
    if clean:
      removeArtifact(binary)
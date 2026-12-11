import QtQuick
import Quickshell.Io
import "Godaddy.js" as Godaddy

// One run of bin/godaddy. Its output and its exit status arrive as two
// separate events in no promised order; this waits for both and reports once,
// as a parsed envelope. A run that is cancelled reports nothing.
Process {
  id: request

  required property string helper
  // Anything at or past this many bytes was cut off by the helper's cap.
  property int maxBytes: 4 * 1024 * 1024

  property bool cancelled: false
  property bool haveText: false
  property bool haveExit: false
  property string output: ""
  property int exitStatus: 0
  // A run asked for while another is in flight waits for it rather than
  // killing it, so the two runs' events can never be mixed up. The one in
  // flight is then ignored, since a newer question replaced it.
  property var queuedArgs: null
  readonly property bool busy: request.running || request.queuedArgs !== null

  signal settled(var envelope)

  function start(args) {
    if (request.running) {
      request.cancelled = true
      request.queuedArgs = args
      return
    }
    request.cancelled = false
    request.haveText = false
    request.haveExit = false
    request.output = ""
    request.exitStatus = 0
    request.command = [request.helper].concat(args)
    request.running = true
  }

  // Forget the run in flight and anything queued. The process is left to end
  // on its own: every gddy call the helper makes has a time limit.
  function cancel() {
    request.queuedArgs = null
    if (request.running)
      request.cancelled = true
  }

  function finish() {
    if (!request.haveText || !request.haveExit)
      return
    request.haveText = false
    request.haveExit = false
    if (request.queuedArgs !== null) {
      var next = request.queuedArgs
      request.queuedArgs = null
      Qt.callLater(function () {
        request.start(next)
      })
      return
    }
    if (request.cancelled)
      return

    var envelope
    if (request.output.length >= request.maxBytes)
      envelope = { ok: false, code: "OVERSIZED", message: "" }
    else {
      envelope = Godaddy.parseEnvelope(request.output)
      // Without JSON to explain it, the exit status is all there is.
      if (!envelope.ok && envelope.code === "UNREADABLE" && request.exitStatus !== 0)
        envelope = { ok: false, code: Godaddy.codeForExit(request.exitStatus), message: "" }
    }
    request.output = ""
    request.settled(envelope)
  }

  stdout: StdioCollector {
    waitForEnd: true
    onStreamFinished: {
      request.output = text
      request.haveText = true
      request.finish()
    }
  }
  stderr: StdioCollector {
    waitForEnd: true
  }
  onExited: function (exitCode) {
    request.exitStatus = exitCode
    request.haveExit = true
    request.finish()
  }
}

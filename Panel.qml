import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Key lookup: press a combo or type a word, see what it is bound to, and
// only run it if you then press Enter.
//
// Opening the panel registers a Hyprland submap whose only binding is Escape
// (through `hyprctl eval`, so nothing has to be added to the user's config)
// and switches to it; closing goes back to whatever submap was active
// before. keylookup-submap does both, one at a time. In a submap none of the normal bindings fire, so every
// combo falls through to this window, which matches it against
// `hyprctl binds` by raw keycode + modifier mask. Escape is a real Hyprland
// binding in that submap, so it gets you out even if the shell has gone.
// keylookup-data resolves named binds (K, RETURN, XF86AudioMute) to keycodes
// through the active keymap, and attaches how the Super+K menu would run
// each one (`omarchy-menu-keybindings --records`), so Enter runs a binding
// exactly the way that menu does.
//
// Keys:
//   combo with Super/Ctrl/Alt  -> look it up
//   plain letters / Backspace  -> search by name
//   Up / Down                  -> move the highlight
//   Enter                      -> run the highlighted binding
//   Esc                        -> close (the submap's own binding)
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property bool loading: false
  property var binds: []
  property var labels: ({})

  // The last combo pressed, or the search being typed. One or the other.
  property int pressedCode: 0
  property int pressedMask: 0
  property int liveMask: 0
  property string searchText: ""
  property int selected: 0
  property string notice: ""

  readonly property bool searching: searchText !== ""

  readonly property string pluginDir: {
    var url = String(Qt.resolvedUrl("."))
    return url.indexOf("file://") === 0 ? decodeURIComponent(url.slice(7)) : url
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property string pluginId: (root.manifest && root.manifest.id) || "io.github.keithven.key-lookup"
  // Namespaced, so it can't collide with a submap of the user's own.
  readonly property string submapName: root.pluginId

  // Entering and leaving the submap run one at a time (keylookup-submap),
  // so a quick open-then-close always enters before it leaves. wantSubmap is
  // what the panel wants; inSubmap is what has actually happened.
  property bool wantSubmap: false
  property bool inSubmap: false
  property string previousSubmap: "reset"

  function syncSubmap() {
    if (submapProc.running) return
    if (root.wantSubmap && !root.inSubmap) {
      submapProc.entering = true
      submapProc.command = [root.pluginDir + "/keylookup-submap", "enter", root.submapName,
        "omarchy-shell", "-q", "shell", "hide", root.pluginId]
      submapProc.running = true
    } else if (!root.wantSubmap && root.inSubmap) {
      submapProc.entering = false
      submapProc.command = [root.pluginDir + "/keylookup-submap", "leave", root.submapName, root.previousSubmap]
      submapProc.running = true
    }
  }

  // Kept loaded (manifest keepLoaded), so this only happens when the plugin
  // is switched off or the shell restarts. Don't leave shortcuts paused: the
  // helper's lock makes this wait for an enter that's still running.
  Component.onDestruction: {
    if (root.inSubmap || submapProc.running)
      Quickshell.execDetached([root.pluginDir + "/keylookup-submap", "leave", root.submapName, root.previousSubmap])
  }

  Process {
    id: submapProc
    property bool entering: false
    stdout: StdioCollector { id: submapOut }
    onExited: function(exitCode) {
      if (entering) {
        root.inSubmap = exitCode === 0
        if (root.inSubmap) root.previousSubmap = String(submapOut.text).trim() || "reset"
      } else {
        root.inSubmap = false
      }
      Qt.callLater(root.syncSubmap)
    }
  }

  function open(payloadJson) {
    root.opened = true
    root.pressedCode = 0
    root.pressedMask = 0
    root.liveMask = 0
    root.searchText = ""
    root.selected = 0
    root.notice = ""
    // A payload can preset a combo ({"code": 36, "mask": 65}) or a search
    // ({"search": "browser"}) to preview the panel without a keyboard.
    try {
      var payload = JSON.parse(payloadJson || "{}") || {}
      if (payload.code) { root.pressedCode = Number(payload.code) || 0; root.pressedMask = Number(payload.mask) || 0 }
      if (payload.search) root.searchText = String(payload.search).slice(0, 40)
    } catch (e) {}
    root.wantSubmap = true
    root.syncSubmap()
    // Bindings can change between summons; read them fresh each time.
    root.loading = true
    dataProc.running = false
    dataProc.running = true
    Qt.callLater(function() {
      if (root.opened) keyCatcher.forceActiveFocus()
    })
  }

  function close() {
    root.opened = false
    // Leave the submap however we were closed (scrim click, IPC, Escape,
    // Enter). If Escape already left it, or another submap has taken over,
    // keylookup-submap leaves things as they are.
    root.wantSubmap = false
    root.syncSubmap()
  }

  function dismiss() {
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide(root.pluginId)
    else close()
  }

  // Close first (so the submap is gone and the previous window has focus
  // again), then run it the way the Super+K menu would. Arguments go through
  // as argv, never through a shell string.
  function runBinding(b) {
    if (!b) return
    if (!b.dispatcher) { root.notice = strings.t("cantRun"); return }
    root.dismiss()
    Quickshell.execDetached(["env", "-u", "MALLOC_CONF", "bash", "-c",
      "sleep 0.2; exec omarchy-menu-keybindings --dispatch \"$1\" \"$2\"",
      "keylookup", String(b.dispatcher), String(b.arg || "")])
  }

  // Qt modifier flags -> Hyprland modmask bits.
  function maskOf(mods) {
    var m = 0
    if (mods & Qt.ShiftModifier) m |= 1
    if (mods & Qt.ControlModifier) m |= 4
    if (mods & Qt.AltModifier) m |= 8
    if (mods & Qt.MetaModifier) m |= 64
    return m
  }

  function modNames(mask) {
    var out = []
    if (mask & 64) out.push("SUPER")
    if (mask & 4) out.push("CTRL")
    if (mask & 8) out.push("ALT")
    if (mask & 1) out.push("SHIFT")
    return out
  }

  function isModifierKey(key) {
    return key === Qt.Key_Shift || key === Qt.Key_Control || key === Qt.Key_Alt
      || key === Qt.Key_Meta || key === Qt.Key_Super_L || key === Qt.Key_Super_R
      || key === Qt.Key_AltGr || key === Qt.Key_Hyper_L || key === Qt.Key_Hyper_R
  }

  function keyLabel(code) {
    var l = root.labels[String(code)]
    return l ? l : ("keycode " + code)
  }

  function comboParts(mask, code) {
    var parts = modNames(mask)
    if (code > 0) parts.push(keyLabel(code))
    return parts
  }

  function comboText(mask, code) {
    return comboParts(mask, code).join(" + ")
  }

  // Exact matches for the pressed combo.
  readonly property var matches: {
    var out = []
    if (!pressedCode || searching) return out
    for (var i = 0; i < binds.length; i++) {
      var b = binds[i]
      if (b.keycode === pressedCode && b.modmask === pressedMask) out.push(b)
    }
    return out
  }

  // What the list shows: the pressed key under every modifier (exact match
  // first), or the bindings whose name or combo holds every typed word.
  readonly property var results: {
    var out = []
    var i, b
    if (searching) {
      var words = searchText.toLowerCase().split(/\s+/).filter(function(w) { return w !== "" })
      var seen = {}
      for (i = 0; i < binds.length && out.length < 8; i++) {
        b = binds[i]
        var hay = (b.description + " " + comboText(b.modmask, b.keycode)).toLowerCase()
        var ok = words.every(function(w) { return hay.indexOf(w) !== -1 })
        var id = b.description + "|" + b.modmask + "|" + b.keycode
        if (ok && !seen[id]) { seen[id] = true; out.push(b) }
      }
      return out
    }
    if (!pressedCode) return out
    out = matches.slice()
    var others = []
    for (i = 0; i < binds.length; i++) {
      b = binds[i]
      if (b.keycode === pressedCode && b.modmask !== pressedMask) others.push(b)
    }
    others.sort(function(a, c) { return a.modmask - c.modmask })
    return out.concat(others)
  }

  onResultsChanged: { root.selected = 0; root.notice = "" }

  function isExact(b) {
    return !searching && b.keycode === pressedCode && b.modmask === pressedMask
  }

  Process {
    id: dataProc
    command: [root.pluginDir + "/keylookup-data"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var parsed = JSON.parse(text)
          root.binds = Array.isArray(parsed.binds) ? parsed.binds : []
          root.labels = parsed.labels || {}
        } catch (e) {
          root.binds = []
        }
        root.loading = false
      }
    }
    onExited: root.loading = false
  }

  // ---- Look: a themed card on a scrim. Keys are drawn as keycaps so the
  //      combo reads at a glance; the highlighted row is what Enter runs.
  readonly property color cardBg: Commons.Color.popups.background
  readonly property color cardText: Commons.Color.popups.text
  readonly property color cardBorder: Commons.Color.popups.border
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.rgba(cardText.r, cardText.g, cardText.b, 0.5)
  readonly property color faint: Qt.rgba(cardText.r, cardText.g, cardText.b, 0.12)

  readonly property var shownParts: pressedCode
    ? comboParts(pressedMask, pressedCode)
    : (liveMask ? comboParts(liveMask, 0) : [])

  component Plain: Text {
    textFormat: Text.PlainText
    color: root.cardText
    font.family: Style.font.family
    font.pixelSize: Style.font.body * 1.3
  }

  // One key, as a cap. `big` for the hero row, small for the list.
  component Keycap: Rectangle {
    id: cap
    property string label: ""
    property bool big: false
    property bool lit: false
    implicitWidth: Math.max(implicitHeight, capText.implicitWidth + Style.space(big ? 28 : 14))
    implicitHeight: capText.implicitHeight + Style.space(big ? 18 : 8)
    radius: Style.cornerRadius
    color: lit ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14) : root.faint
    border.width: 1
    border.color: lit ? root.accent : Qt.rgba(root.cardText.r, root.cardText.g, root.cardText.b, 0.25)
    Plain {
      id: capText
      anchors.centerIn: parent
      text: cap.label
      color: cap.lit ? root.accent : root.cardText
      font.pixelSize: cap.big ? Style.font.title * 2 : Style.font.body * 1.1
      font.bold: true
    }
  }

  component Combo: Row {
    id: combo
    property var parts: []
    property bool big: false
    property bool lit: false
    spacing: Style.space(big ? 10 : 5)
    Repeater {
      model: combo.parts
      Row {
        required property var modelData
        required property int index
        spacing: Style.space(combo.big ? 10 : 5)
        Plain {
          visible: index > 0
          text: "+"
          color: root.dim
          anchors.verticalCenter: parent.verticalCenter
          font.pixelSize: combo.big ? Style.font.title * 1.6 : Style.font.body
        }
        Keycap { label: modelData; big: combo.big; lit: combo.lit }
      }
    }
  }

  component Hint: Row {
    property string keys: ""
    property string label: ""
    spacing: Style.space(6)
    Keycap { label: parent.keys; anchors.verticalCenter: parent.verticalCenter }
    Plain {
      text: parent.label
      color: root.dim
      font.pixelSize: Style.font.caption * 1.3
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  OverlayWindow {
    shown: root.opened
    WlrLayershell.namespace: "omarchy-key-lookup"

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.6)
      MouseArea { anchors.fill: parent; onClicked: root.dismiss() }
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true

      Keys.onPressed: function(event) {
        event.accepted = true
        var mask = root.maskOf(event.modifiers)
        root.liveMask = mask
        if (root.isModifierKey(event.key)) return
        var chorded = (mask & (4 | 8 | 64)) !== 0

        if (!chorded) {
          // Only reached when the panel is open without the submap (summoned
          // some other way); with the submap, Hyprland's Escape bind closes it.
          if (event.key === Qt.Key_Escape) {
            if (root.searching) root.searchText = ""
            else root.dismiss()
            return
          }
          if (event.key === Qt.Key_Down) {
            if (root.results.length) root.selected = (root.selected + 1) % root.results.length
            return
          }
          if (event.key === Qt.Key_Up) {
            if (root.results.length) root.selected = (root.selected - 1 + root.results.length) % root.results.length
            return
          }
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.runBinding(root.results[root.selected])
            return
          }
          if (event.key === Qt.Key_Backspace) {
            root.searchText = root.searchText.slice(0, -1)
            return
          }
          // Plain typing searches. No binding uses a bare letter, so nothing
          // is lost; Shift+letter just types a capital.
          var t = event.text
          if (t && t.length === 1 && t >= " " && (root.searching || t !== " ")) {
            if (root.searchText.length < 40) root.searchText += t
            root.pressedCode = 0
            return
          }
        }

        // Anything else is a combo to look up (Super/Ctrl/Alt chords, and
        // bare keys like F1, Print or the media keys).
        root.searchText = ""
        root.pressedCode = event.nativeScanCode
        root.pressedMask = mask
      }
      Keys.onReleased: function(event) {
        event.accepted = true
        root.liveMask = root.maskOf(event.modifiers)
      }

      Rectangle {
        id: card
        anchors.centerIn: parent
        width: Style.space(640)
        height: body.implicitHeight + Style.space(64)
        color: root.cardBg
        radius: Style.cornerRadius
        border.width: 2
        border.color: root.cardBorder
        MouseArea { anchors.fill: parent; onClicked: {} }

        ColumnLayout {
          id: body
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.margins: Style.space(32)
          spacing: 0

          // Header
          RowLayout {
            Layout.fillWidth: true
            Plain {
              text: strings.t("title")
              color: root.dim
              font.pixelSize: Style.font.caption * 1.3
              font.bold: true
              font.letterSpacing: 2
            }
            Item { Layout.fillWidth: true }
            Plain {
              text: strings.t("safe")
              color: root.dim
              font.pixelSize: Style.font.caption * 1.3
            }
          }

          // Hero: the combo as keycaps, the search being typed, or a prompt.
          Item {
            Layout.fillWidth: true
            Layout.topMargin: Style.space(28)
            implicitHeight: Math.max(heroCombo.implicitHeight, heroText.implicitHeight)

            Combo {
              id: heroCombo
              anchors.horizontalCenter: parent.horizontalCenter
              visible: !root.searching && root.shownParts.length > 0
              parts: root.shownParts
              big: true
              lit: root.pressedCode !== 0 && root.matches.length > 0
            }
            Row {
              id: heroText
              anchors.centerIn: parent
              visible: root.searching || root.shownParts.length === 0
              spacing: Style.space(2)
              Plain {
                text: root.searching ? root.searchText : strings.t("prompt")
                color: root.searching ? root.cardText : root.dim
                font.pixelSize: Style.font.title * 1.5
                font.bold: root.searching
              }
              Rectangle {
                visible: root.searching
                width: 2
                height: parent.height
                color: root.accent
              }
            }
          }

          // The answer for a pressed combo.
          Plain {
            Layout.fillWidth: true
            Layout.topMargin: Style.space(18)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            visible: !root.searching && (root.pressedCode !== 0 || root.loading)
            text: root.loading ? strings.t("loading")
              : root.matches.length === 0 ? strings.t("unbound")
              : root.matches.map(function(m) {
                  return m.description + (m.release ? "  " + strings.t("onRelease") : "")
                }).join("\n")
            color: root.matches.length > 0 ? root.accent : root.dim
            font.pixelSize: Style.font.title * 1.5
            font.bold: root.matches.length > 0
          }

          Plain {
            visible: root.searching && root.results.length === 0 && !root.loading
            Layout.fillWidth: true
            Layout.topMargin: Style.space(18)
            horizontalAlignment: Text.AlignHCenter
            text: strings.t("noMatches")
            color: root.dim
          }

          // The list: Up/Down moves the highlight, Enter or a click runs it.
          Rectangle {
            visible: root.results.length > 0
            Layout.fillWidth: true
            Layout.topMargin: Style.space(24)
            Layout.preferredHeight: 1
            color: root.faint
          }
          Plain {
            visible: root.results.length > 0
            Layout.topMargin: Style.space(16)
            Layout.bottomMargin: Style.space(8)
            text: (root.searching ? strings.t("matchesLabel") : strings.t("thisKey")).toUpperCase()
            color: root.dim
            font.pixelSize: Style.font.caption * 1.3
            font.bold: true
            font.letterSpacing: 1.5
          }

          Repeater {
            model: root.results
            delegate: Rectangle {
              id: row
              required property var modelData
              required property int index
              readonly property bool current: index === root.selected
              Layout.fillWidth: true
              implicitHeight: rowContent.implicitHeight + Style.space(14)
              radius: Style.cornerRadius
              color: current ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.12) : "transparent"

              Rectangle {
                visible: row.current
                width: 3
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                color: root.accent
              }

              RowLayout {
                id: rowContent
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(14)
                anchors.rightMargin: Style.space(12)
                spacing: Style.space(16)

                Item {
                  Layout.preferredWidth: Style.space(250)
                  implicitHeight: rowCombo.implicitHeight
                  Combo {
                    id: rowCombo
                    parts: root.comboParts(row.modelData.modmask, row.modelData.keycode)
                    lit: root.isExact(row.modelData)
                  }
                }
                Plain {
                  Layout.fillWidth: true
                  text: row.modelData.description
                  elide: Text.ElideRight
                  color: row.current ? root.accent : root.cardText
                  font.bold: row.current
                }
                Plain {
                  visible: row.current
                  text: row.modelData.dispatcher ? "↵" : "—"
                  color: root.accent
                }
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.selected = row.index
                onClicked: root.runBinding(row.modelData)
              }
            }
          }

          Plain {
            visible: root.notice !== ""
            Layout.fillWidth: true
            Layout.topMargin: Style.space(10)
            horizontalAlignment: Text.AlignHCenter
            text: root.notice
            color: root.dim
          }

          // Footer: the keys this panel answers to.
          Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: Style.space(24)
            Layout.preferredHeight: 1
            color: root.faint
          }
          Row {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Style.space(16)
            spacing: Style.space(22)
            Hint { keys: "abc"; label: strings.t("hintType") }
            Hint { keys: "↑↓"; label: strings.t("hintSelect") }
            Hint { keys: "↵"; label: strings.t("hintRun") }
            Hint { keys: "Esc"; label: strings.t("hintClose") }
          }
        }
      }
    }
  }
}

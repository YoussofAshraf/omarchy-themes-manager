import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as OmarchyTheme
import qs.Ui
import "Model.js" as Model

// Theme Picker & Installer panel: a full-size overlay in the shape of the Plugin
// Manager, with two tabs.
//
//   Installed  every theme on this machine, a list beside a details pane.
//              Selecting a theme only shows it; Apply (or Enter) applies it.
//              Live preview (P) is opt-in per visit: moving the selection
//              then applies themes on the fly and Esc goes back.
//   Browse     the community catalog from omarchy.org/themes as a card grid;
//              Enter installs and applies the selected theme in place.
//
// The shell loads this as the plugin's `panel` entry point and calls
// open()/close(). keepLoaded keeps it alive so a revert started on close can
// finish after the window is gone.
//
// Every change goes through Omarchy's own commands (see bin/). When a theme
// change needs root, Omarchy's polkit prompt asks for the password; this
// panel never sees it.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  readonly property string pluginId: manifest && manifest.id ? String(manifest.id) : "omarchy-themes-manager"
  readonly property string binDir: decodeURIComponent(Qt.resolvedUrl("bin").toString().replace(/^file:\/\//, ""))
  readonly property string homeDir: Quickshell.env("HOME")

  readonly property color foreground: OmarchyTheme.Color.menu.text
  readonly property color secondaryForeground: Util.alpha(foreground, 0.54)
  readonly property color faint: Util.alpha(foreground, 0.12)
  readonly property color accent: OmarchyTheme.Color.accent
  readonly property color urgent: OmarchyTheme.Color.urgent
  readonly property string fontFamily: Style.font.family

  // ---- State -----------------------------------------------------------------

  property string activeTab: "installed"
  property var themes: []
  property var catalog: []
  property var updates: ({})
  property bool themesLoaded: false
  property bool catalogLoaded: false
  property string catalogError: ""
  property string currentSlug: ""

  // Installed tab
  property string installedQuery: ""
  property string sourceFilter: "all"
  property string modeFilter: "all"
  property string selectedSlug: ""
  // Browse tab
  property string browseQuery: ""
  property string availFilter: "all"
  property string sortOrder: "az"
  property int browseIndex: 0

  // Live preview
  property bool livePreview: false
  property string originalSlug: ""     // what Esc goes back to
  property string pendingApply: ""     // newest apply waiting for the running one
  property string pendingKind: ""

  // Actions: one at a time.
  property string busyKind: ""
  property string busySlug: ""
  property string actionErr: ""
  property string confirmSlug: ""

  readonly property bool busy: busyKind !== ""
  readonly property bool previewing: currentSlug !== "" && originalSlug !== "" && currentSlug !== originalSlug
  readonly property int pendingUpdates: Model.pendingCount(updates)

  readonly property var installedView: Model.filterInstalled(themes, installedQuery, sourceFilter, modeFilter)
  readonly property var installedIdx: Model.installedIndex(themes)
  readonly property var browseView: Model.filterCatalog(catalog, installedIdx, browseQuery, availFilter, sortOrder)
  readonly property var selectedTheme: {
    var i = Model.indexOfSlug(themes, selectedSlug)
    return i >= 0 ? themes[i] : null
  }
  readonly property var selectedEntry: browseIndex >= 0 && browseIndex < browseView.length ? browseView[browseIndex] : null

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Lifecycle (called by the shell) ----------------------------------------

  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (e) {}
    activeTab = payload.tab === "browse" ? "browse" : "installed"
    currentFile.reload()
    originalSlug = currentSlug
    selectedSlug = currentSlug
    confirmSlug = ""
    // Themes change only on Apply/Enter; P turns live preview on for this visit.
    livePreview = false
    opened = true
    refreshThemes()
    if (activeTab === "browse") loadCatalog(false)
    Qt.callLater(function() { if (root.opened) keyCatcher.forceActiveFocus() })
  }

  function close() {
    opened = false
    previewTimer.stop()
    confirmSlug = ""
    searchInput.text = ""
    // Closing without Enter undoes a live preview.
    if (originalSlug !== "" && currentSlug !== originalSlug) requestApply(originalSlug, "revert")
  }

  function dismiss() {
    if (!opened) return
    if (shell && typeof shell.hide === "function") shell.hide(pluginId)
    else close()
  }

  // ---- Data ---------------------------------------------------------------------

  function refreshThemes() {
    if (listProc.running) return
    listProc.command = [binDir + "/list-themes"]
    listProc.running = true
  }

  function loadCatalog(force) {
    if (catalogProc.running) return
    catalogError = ""
    catalogProc.command = force ? [binDir + "/fetch-catalog", "--force"] : [binDir + "/fetch-catalog"]
    catalogProc.running = true
  }

  function refresh() {
    refreshThemes()
    if (activeTab === "browse") loadCatalog(true)
  }

  // ---- Actions ---------------------------------------------------------------------

  function setTab(tab) {
    if (tab === activeTab) return
    previewTimer.stop()
    activeTab = tab
    searchInput.text = tab === "browse" ? browseQuery : installedQuery
    confirmSlug = ""
    if (tab === "browse" && !catalogLoaded) loadCatalog(false)
  }

  function runAction(kind, slug, command) {
    if (busy) return false
    actionErr = ""
    busyKind = kind
    busySlug = slug
    actionProc.command = command
    actionProc.running = true
    return true
  }

  // Applies queue behind whatever is running; only the newest one waits.
  function requestApply(slug, kind) {
    if (!Model.isSafeSlug(slug)) return
    if (busy) { pendingApply = slug; pendingKind = kind; return }
    if (slug === currentSlug && kind !== "keep") return
    runAction(kind, slug, [binDir + "/apply-theme", slug])
  }

  function selectTheme(slug) {
    if (slug === selectedSlug) return
    selectedSlug = slug
    confirmSlug = ""
    if (livePreview && opened) previewTimer.restart()
  }

  function moveSelection(delta) {
    var list = installedView
    if (list.length === 0) return
    var i = Model.indexOfSlug(list, selectedSlug)
    i = i < 0 ? 0 : Math.max(0, Math.min(list.length - 1, i + delta))
    selectTheme(list[i].slug)
  }

  function moveBrowse(delta) {
    if (browseView.length === 0) return
    browseIndex = Math.max(0, Math.min(browseView.length - 1, browseIndex + delta))
    browseGrid.positionViewAtIndex(browseIndex, GridView.Contain)
  }

  // Enter on Installed: make the selected theme the one that stays.
  function keepSelected() {
    if (!selectedTheme) return
    previewTimer.stop()
    originalSlug = selectedTheme.slug
    if (currentSlug !== selectedTheme.slug) requestApply(selectedTheme.slug, "keep")
    else toast.show(strings.t("done.keep").arg(selectedTheme.name), false)
  }

  function togglePreview() {
    livePreview = !livePreview
    if (!livePreview && previewing) requestApply(originalSlug, "revert")
    toast.show(livePreview ? strings.t("preview.on") : strings.t("preview.off"), false)
    // Where applying a theme asks for a password, live preview would ask on
    // every move: say so rather than train anyone to type it into dialogs.
    if (livePreview && !passwordCheck.running) {
      passwordCheck.command = [binDir + "/preview-needs-password"]
      passwordCheck.running = true
    }
  }

  function removeSelected() {
    var t = selectedTheme
    if (!Model.canRemove(t, currentSlug) || t.slug === originalSlug) return
    if (confirmSlug !== t.slug) { confirmSlug = t.slug; confirmTimer.restart(); return }
    confirmSlug = ""
    runAction("remove", t.slug, [binDir + "/remove-theme", t.slug])
  }

  function updateSelected() {
    var t = selectedTheme
    if (!Model.canUpdate(t, updates)) return
    runAction("update", t.slug, [binDir + "/update-theme", t.slug])
  }

  function updateAll() { runAction("updateAll", "", [binDir + "/update-theme", "--all"]) }
  function checkUpdates() { runAction("check", "", [binDir + "/check-updates"]) }

  function installSelected() {
    var e = selectedEntry
    if (!e) return
    var have = Model.installedFor(e, installedIdx)
    if (have) {
      // Already here: just switch to it.
      originalSlug = have.slug
      requestApply(have.slug, "keep")
      return
    }
    runAction("install", e.slug, [binDir + "/install-theme", e.repo])
  }

  function openRepo(url) {
    var safe = Model.webRepoUrl(url)
    if (safe !== "") Qt.openUrlExternally(safe)
  }

  function openFolder(dir) {
    if (!dir || dir.charAt(0) !== "/") return
    folderProc.command = ["xdg-open", dir]
    folderProc.running = true
  }

  function busyLabel() {
    var name = Model.displayName(busySlug)
    switch (busyKind) {
      case "preview": return strings.t("busy.preview").arg(name)
      case "revert": return strings.t("busy.revert").arg(name)
      case "keep": return strings.t("busy.apply").arg(name)
      case "remove": return strings.t("busy.remove").arg(name)
      case "update": return strings.t("busy.update").arg(name)
      case "updateAll": return strings.t("busy.updateAll")
      case "check": return strings.t("busy.check")
      case "install": return strings.t("busy.install").arg(name)
    }
    return ""
  }

  function filterLabel(kind, value) { return strings.t(kind + "." + value) }

  // ---- Processes ---------------------------------------------------------------------

  FileView {
    id: currentFile
    path: root.homeDir + "/.local/state/omarchy/current/theme.name"
    watchChanges: true
    blockLoading: true
    onFileChanged: reload()
    onLoaded: root.currentSlug = String(text() || "").trim()
  }

  Timer { id: previewTimer; interval: 650; onTriggered: if (root.opened && root.livePreview && root.selectedSlug !== "") root.requestApply(root.selectedSlug, "preview") }
  Timer { id: confirmTimer; interval: 4000; onTriggered: root.confirmSlug = "" }

  Process {
    id: listProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.themes = Model.parseThemes(text)
        root.themesLoaded = true
        if (root.selectedSlug === "" || Model.indexOfSlug(root.themes, root.selectedSlug) < 0)
          root.selectedSlug = root.currentSlug
      }
    }
  }

  Process {
    id: catalogProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseCatalog(text)
        if (parsed.length > 0) root.catalog = parsed
        root.catalogLoaded = true
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: { var e = Model.errorLine(text); if (e !== "") root.catalogError = e }
    }
  }

  Process { id: folderProc }

  Process {
    id: passwordCheck
    onExited: function(exitCode) {
      if (exitCode === 0 && root.livePreview) toast.show(strings.t("preview.password"), true)
    }
  }

  Process {
    id: actionProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (root.busyKind === "check") root.updates = Model.parseUpdates(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.actionErr = Model.errorLine(text)
    }
    onExited: function(exitCode) {
      var kind = root.busyKind
      var slug = root.busySlug
      var name = Model.displayName(slug)
      root.busyKind = ""
      root.busySlug = ""
      if (exitCode !== 0) {
        // The helpers' exit codes are business rules (bin/_rules.sh); the
        // heading names the rule, stderr says which theme and why.
        toast.show(strings.t(Model.errorKey(exitCode)) + (root.actionErr !== "" ? " " + root.actionErr : ""), true)
      } else if (kind === "check") {
        toast.show(root.pendingUpdates === 0 ? strings.t("upToDate")
          : strings.tn("updatesFound", root.pendingUpdates).arg(OmarchyTheme.I18n.formatNumber(root.pendingUpdates)), false)
      } else if (kind === "install") {
        // omarchy-theme-install applies what it installs: that is now the keeper.
        root.originalSlug = slug
        root.selectedSlug = slug
        toast.show(strings.t("done.install").arg(name), false)
      } else if (kind === "keep") {
        toast.show(strings.t("done.keep").arg(name), false)
      } else if (kind === "remove" || kind === "update" || kind === "updateAll") {
        toast.show(kind === "updateAll" ? strings.t("done.updateAll") : strings.t("done." + kind).arg(name), false)
        if (kind === "update") { var u = Object.assign({}, root.updates); u[slug] = 0; root.updates = u }
        if (kind === "updateAll") root.updates = ({})
        if (kind === "remove" && root.selectedSlug === slug) root.selectedSlug = root.currentSlug
      }
      if (kind === "install" || kind === "remove" || kind === "update" || kind === "updateAll") root.refreshThemes()
      if (root.pendingApply !== "") {
        var next = root.pendingApply, nextKind = root.pendingKind
        root.pendingApply = ""
        root.pendingKind = ""
        Qt.callLater(function() { root.requestApply(next, nextKind) })
      }
    }
  }

  // ---- Window ---------------------------------------------------------------------

  PanelWindow {
    id: window
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-themes-manager"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Rectangle {
      anchors.fill: parent
      color: OmarchyTheme.Color.menu.scrim
      MouseArea { anchors.fill: parent; onClicked: root.dismiss() }
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Math.min(Style.space(1180), window.width - Style.gapsOut * 4)
      height: Math.min(Style.space(820), window.height - Style.gapsOut * 4)
      radius: Style.cornerRadius
      color: OmarchyTheme.Color.menu.background
      borderSpec: Border.surfaceSpec("menu", "border", OmarchyTheme.Color.menu.border, Math.max(1, Style.space(2)))
      padding: Style.spacing.panelPadding

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1 : 0.97
      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

      MouseArea { anchors.fill: parent; onClicked: keyCatcher.forceActiveFocus() }

      Item {
        id: keyCatcher
        anchors.fill: parent
        anchors.leftMargin: card.contentLeftInset
        anchors.rightMargin: card.contentRightInset
        anchors.topMargin: card.contentTopInset
        anchors.bottomMargin: card.contentBottomInset
        focus: true

        Keys.onPressed: function(event) {
          var k = event.key
          var t = event.text.toLowerCase()
          var handled = true
          if (k === Qt.Key_Escape) {
            if (root.confirmSlug !== "") root.confirmSlug = ""
            else root.dismiss()
          }
          else if (t === "1") root.setTab("installed")
          else if (t === "2") root.setTab("browse")
          else if (t === "/") searchInput.forceActiveFocus()
          else if (t === "r" && (event.modifiers & Qt.ControlModifier)) root.refresh()
          else if (root.activeTab === "installed") {
            if (k === Qt.Key_Down || t === "j") root.moveSelection(1)
            else if (k === Qt.Key_Up || t === "k") root.moveSelection(-1)
            else if (k === Qt.Key_PageDown) root.moveSelection(8)
            else if (k === Qt.Key_PageUp) root.moveSelection(-8)
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) root.keepSelected()
            else if (t === "p") root.togglePreview()
            else if (t === "u") root.updateSelected()
            else if (t === "c") root.checkUpdates()
            else if (k === Qt.Key_Delete || t === "x") root.removeSelected()
            else if (t === "s") root.sourceFilter = Model.nextOf(["all", "builtin", "git", "local", "customized", "linked"], root.sourceFilter)
            else if (t === "m") root.modeFilter = Model.nextOf(["all", "dark", "light"], root.modeFilter)
            else handled = false
          } else {
            var cols = browseGrid.columns
            if (k === Qt.Key_Right || t === "l") root.moveBrowse(1)
            else if (k === Qt.Key_Left || t === "h") root.moveBrowse(-1)
            else if (k === Qt.Key_Down || t === "j") root.moveBrowse(cols)
            else if (k === Qt.Key_Up || t === "k") root.moveBrowse(-cols)
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) root.installSelected()
            else if (t === "o" && root.selectedEntry) root.openRepo(root.selectedEntry.repo)
            else if (t === "a") { root.availFilter = Model.nextOf(["all", "available", "installed"], root.availFilter); root.browseIndex = 0 }
            else if (t === "s") { root.sortOrder = Model.nextOf(["az", "za"], root.sortOrder); root.browseIndex = 0 }
            else handled = false
          }
          event.accepted = handled
        }

        ColumnLayout {
          anchors.fill: parent
          spacing: Style.space(14)

          // ---- Header ----
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(10)

            PlainText {
              text: "󰏘"
              color: root.foreground
              font.pixelSize: Style.font.display
            }
            PlainText {
              text: strings.t("title")
              color: root.foreground
              font.pixelSize: Style.font.display
              font.bold: true
            }
            PlainText {
              Layout.alignment: Qt.AlignBaseline
              Layout.fillWidth: true
              elide: Text.ElideRight
              color: root.secondaryForeground
              font.pixelSize: Style.font.caption
              text: root.activeTab === "installed"
                ? [strings.tn("summary.installed", root.themes.length).arg(OmarchyTheme.I18n.formatNumber(root.themes.length)),
                   root.catalog.length > 0 ? strings.tn("summary.catalog", root.catalog.length).arg(OmarchyTheme.I18n.formatNumber(root.catalog.length)) : "",
                   root.pendingUpdates > 0 ? strings.tn("summary.updates", root.pendingUpdates).arg(OmarchyTheme.I18n.formatNumber(root.pendingUpdates)) : ""]
                   .filter(function(s) { return s !== "" }).join("  ·  ")
                : strings.t("summary.showing").arg(OmarchyTheme.I18n.formatNumber(root.browseView.length)).arg(OmarchyTheme.I18n.formatNumber(root.catalog.length))
            }

            PlainText {
              visible: root.activeTab === "browse"
              text: "󰖟  omarchy.org/themes"
              color: siteMouse.containsMouse ? root.accent : root.secondaryForeground
              font.pixelSize: Style.font.caption
              font.underline: siteMouse.containsMouse
              MouseArea { id: siteMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Qt.openUrlExternally("https://omarchy.org/themes/") }
            }

            Button {
              visible: root.activeTab === "installed"
              iconText: root.livePreview ? "󰈈" : "󰈉"
              text: strings.t("preview.label")
              tooltipText: strings.t("preview.tooltip")
              bordered: true
              selected: root.livePreview
              fontSize: Style.font.bodySmall
              onClicked: root.togglePreview()
            }
            Button {
              text: strings.t("tab.installed")
              bordered: true
              selected: root.activeTab === "installed"
              fontSize: Style.font.bodySmall
              onClicked: root.setTab("installed")
            }
            Button {
              text: strings.t("tab.browse")
              bordered: true
              selected: root.activeTab === "browse"
              fontSize: Style.font.bodySmall
              onClicked: root.setTab("browse")
            }
            Button {
              iconText: "󰑐"
              tooltipText: strings.t("refresh")
              iconSpinning: listProc.running || catalogProc.running
              onClicked: root.refresh()
            }
          }

          Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.faint }

          // ---- Search and filters ----
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(10)

            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(4)
              PlainText { text: strings.t("search"); color: root.secondaryForeground; font.pixelSize: Style.font.caption }
              Rectangle {
                Layout.fillWidth: true
                implicitHeight: Style.space(32)
                radius: Style.cornerRadius
                color: "transparent"
                border.width: 1
                border.color: searchInput.activeFocus ? root.accent : Util.alpha(root.foreground, 0.25)

                PlainText {
                  id: searchGlyph
                  anchors.left: parent.left; anchors.leftMargin: Style.space(10); anchors.verticalCenter: parent.verticalCenter
                  text: "󰍉"; color: root.secondaryForeground; font.pixelSize: Style.font.bodySmall
                }
                TextInput {
                  id: searchInput
                  anchors.left: searchGlyph.right; anchors.leftMargin: Style.space(8)
                  anchors.right: parent.right; anchors.rightMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  color: root.foreground
                  selectionColor: Util.alpha(root.accent, 0.4)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  clip: true
                  maximumLength: 80
                  onTextChanged: {
                    if (root.activeTab === "browse") { root.browseQuery = text; root.browseIndex = 0 }
                    else root.installedQuery = text
                  }
                  Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Escape) {
                      if (text !== "") text = ""
                      else keyCatcher.forceActiveFocus()
                      event.accepted = true
                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Tab) {
                      keyCatcher.forceActiveFocus()
                      if (root.activeTab === "installed" && root.installedView.length > 0 && Model.indexOfSlug(root.installedView, root.selectedSlug) < 0)
                        root.selectTheme(root.installedView[0].slug)
                      event.accepted = true
                    }
                  }
                  PlainText {
                    visible: searchInput.text === ""
                    text: root.activeTab === "browse" ? strings.t("search.catalog") : strings.t("search.installed")
                    color: Util.alpha(root.foreground, 0.35)
                    font.pixelSize: Style.font.body
                  }
                }
              }
            }

            FilterBox {
              visible: root.activeTab === "installed"
              label: strings.t("filter.source")
              value: root.filterLabel("source", root.sourceFilter)
              onCycle: root.sourceFilter = Model.nextOf(["all", "builtin", "git", "local", "customized", "linked"], root.sourceFilter)
            }
            FilterBox {
              visible: root.activeTab === "installed"
              label: strings.t("filter.mode")
              value: root.filterLabel("mode", root.modeFilter)
              onCycle: root.modeFilter = Model.nextOf(["all", "dark", "light"], root.modeFilter)
            }
            FilterBox {
              visible: root.activeTab === "browse"
              label: strings.t("filter.availability")
              value: root.filterLabel("avail", root.availFilter)
              onCycle: { root.availFilter = Model.nextOf(["all", "available", "installed"], root.availFilter); root.browseIndex = 0 }
            }
            FilterBox {
              visible: root.activeTab === "browse"
              label: strings.t("filter.sort")
              value: root.filterLabel("sort", root.sortOrder)
              onCycle: { root.sortOrder = Model.nextOf(["az", "za"], root.sortOrder); root.browseIndex = 0 }
            }
          }

          // ---- Content ----
          Item {
            id: contentArea
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Installed: list beside details
            RowLayout {
              anchors.fill: parent
              visible: root.activeTab === "installed"
              spacing: Style.space(18)

              ColumnLayout {
                readonly property real paneWidth: Math.round(contentArea.width * 0.4)
                Layout.preferredWidth: paneWidth
                Layout.minimumWidth: paneWidth
                Layout.maximumWidth: paneWidth
                Layout.fillWidth: false
                Layout.fillHeight: true
                spacing: Style.space(6)

                PlainText {
                  text: strings.t("section.installed").toUpperCase() + "  ·  " + OmarchyTheme.I18n.formatNumber(root.installedView.length)
                  color: root.secondaryForeground
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 1
                }
                PlainText {
                  visible: !root.themesLoaded || root.installedView.length === 0
                  text: !root.themesLoaded ? strings.t("loading") : strings.t("empty")
                  color: root.secondaryForeground
                  font.pixelSize: Style.font.bodySmall
                }

                ListView {
                  id: themeList
                  Layout.fillWidth: true
                  Layout.fillHeight: true
                  clip: true
                  spacing: Style.space(2)
                  boundsBehavior: Flickable.StopAtBounds
                  model: root.installedView
                  currentIndex: Model.indexOfSlug(root.installedView, root.selectedSlug)
                  highlightFollowsCurrentItem: false
                  onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)

                  delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool isSelected: modelData.slug === root.selectedSlug
                    readonly property bool isCurrent: modelData.slug === root.currentSlug
                    readonly property bool isKept: modelData.slug === root.originalSlug
                    readonly property int behind: root.updates[modelData.slug] !== undefined ? root.updates[modelData.slug] : -2

                    width: ListView.view.width
                    height: Style.space(58)
                    radius: Style.cornerRadius
                    color: isSelected ? OmarchyTheme.Color.menu.selectedBackground
                      : rowMouse.containsMouse ? Util.alpha(root.foreground, 0.04) : "transparent"

                    MouseArea {
                      id: rowMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: { keyCatcher.forceActiveFocus(); root.selectTheme(row.modelData.slug) }
                      onDoubleClicked: { root.selectTheme(row.modelData.slug); root.keepSelected() }
                    }

                    Rectangle {
                      anchors.left: parent.left; anchors.leftMargin: Style.space(4)
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(4); height: parent.height - Style.space(16)
                      radius: width / 2
                      color: row.isKept ? root.accent : row.isCurrent ? Util.alpha(root.accent, 0.5) : Util.alpha(root.foreground, 0.15)
                    }

                    ColumnLayout {
                      anchors.fill: parent
                      anchors.leftMargin: Style.space(18)
                      anchors.rightMargin: Style.space(10)
                      anchors.topMargin: Style.space(7)
                      anchors.bottomMargin: Style.space(7)
                      spacing: Style.space(4)

                      RowLayout {
                        Layout.fillWidth: true
                        spacing: Style.space(8)
                        PlainText {
                          text: row.behind > 0 ? "󰁝" : row.isKept ? "󰄬" : row.isCurrent ? "󰈈" : ""
                          visible: text !== ""
                          color: row.behind > 0 ? "#f0a050" : row.isKept ? "#78c990" : root.accent
                          font.pixelSize: Style.font.body
                          font.bold: true
                        }
                        PlainText {
                          Layout.fillWidth: true
                          text: row.modelData.name
                          elide: Text.ElideRight
                          color: row.isSelected ? OmarchyTheme.Color.menu.selectedText : root.foreground
                          font.pixelSize: Style.font.title
                          font.bold: true
                        }
                        Pill { text: root.filterLabel("source", row.modelData.kind) }
                        Pill { visible: row.modelData.mode === "light"; text: root.filterLabel("mode", "light") }
                      }
                      Row {
                        spacing: Style.space(3)
                        Repeater {
                          model: row.modelData.swatches
                          Rectangle {
                            required property var modelData
                            width: Style.space(16); height: Style.space(8); radius: Style.space(2)
                            color: modelData
                          }
                        }
                        PlainText {
                          visible: row.modelData.swatches.length === 0
                          text: strings.t("noPalette")
                          color: root.secondaryForeground
                          font.pixelSize: Style.font.caption
                        }
                      }
                    }
                  }
                }
              }

              Rectangle { Layout.fillHeight: true; implicitWidth: 1; color: root.faint }

              // Details pane
              Flickable {
                id: details
                Layout.fillWidth: true
                Layout.minimumWidth: Style.space(200)
                Layout.fillHeight: true
                clip: true
                contentHeight: detailsColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                readonly property var theme: root.selectedTheme

                ColumnLayout {
                  id: detailsColumn
                  width: details.width
                  spacing: Style.space(12)
                  visible: details.theme !== null

                  PlainText {
                    text: details.theme ? details.theme.name : ""
                    color: root.foreground
                    font.pixelSize: Style.font.heading
                    font.bold: true
                  }

                  Flow {
                    Layout.fillWidth: true
                    spacing: Style.space(8)
                    Button {
                      readonly property bool kept: details.theme && details.theme.slug === root.originalSlug && root.currentSlug === root.originalSlug
                      iconText: kept ? "󰄬" : "󰸌"
                      text: kept ? strings.t("active") : root.previewing && details.theme && details.theme.slug === root.currentSlug ? strings.t("keep") : strings.t("apply")
                      bordered: true
                      active: !kept
                      enabled: !kept
                      fontSize: Style.font.bodySmall
                      onClicked: root.keepSelected()
                    }
                    Button {
                      visible: Model.canUpdate(details.theme, root.updates)
                      iconText: "󰚰"
                      text: strings.t("update")
                      bordered: true
                      enabled: !root.busy
                      fontSize: Style.font.bodySmall
                      onClicked: root.updateSelected()
                    }
                    Button {
                      visible: details.theme && details.theme.kind === "git"
                      iconText: "󰑐"
                      text: strings.t("checkUpdates")
                      bordered: true
                      enabled: !root.busy
                      iconSpinning: root.busyKind === "check"
                      fontSize: Style.font.bodySmall
                      onClicked: root.checkUpdates()
                    }
                    Button {
                      visible: Model.canRemove(details.theme, root.currentSlug) && details.theme.slug !== root.originalSlug
                      readonly property bool confirming: details.theme && root.confirmSlug === details.theme.slug
                      iconText: "󰆴"
                      text: confirming ? strings.t("confirmRemove") : strings.t("remove")
                      bordered: true
                      foreground: confirming ? root.urgent : root.foreground
                      enabled: !root.busy
                      fontSize: Style.font.bodySmall
                      onClicked: root.removeSelected()
                    }
                    Button {
                      visible: details.theme && details.theme.repo !== ""
                      iconText: ""
                      text: strings.t("openRepo")
                      bordered: true
                      fontSize: Style.font.bodySmall
                      onClicked: root.openRepo(details.theme.repo)
                    }
                    Button {
                      visible: details.theme && details.theme.dir !== ""
                      iconText: "󰉋"
                      text: strings.t("openFolder")
                      bordered: true
                      fontSize: Style.font.bodySmall
                      onClicked: root.openFolder(details.theme.dir)
                    }
                  }

                  // Preview image, or the palette drawn large when there is none.
                  Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: width * 9 / 16
                    radius: Style.cornerRadius
                    clip: true
                    color: details.theme && details.theme.background !== "" ? details.theme.background : root.faint

                    Image {
                      id: previewImage
                      anchors.fill: parent
                      visible: status === Image.Ready
                      source: details.theme && details.theme.preview !== "" ? "file://" + details.theme.preview : ""
                      fillMode: Image.PreserveAspectCrop
                      asynchronous: true
                      cache: true
                      sourceSize.width: 1200
                    }
                    Column {
                      anchors.centerIn: parent
                      visible: previewImage.status !== Image.Ready
                      spacing: Style.space(10)
                      PlainText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: details.theme ? details.theme.name : ""
                        color: details.theme && details.theme.foreground !== "" ? details.theme.foreground : root.foreground
                        font.pixelSize: Style.font.displayLarge
                        font.bold: true
                      }
                      Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Style.space(6)
                        Repeater {
                          model: details.theme ? details.theme.swatches : []
                          Rectangle { required property var modelData; width: Style.space(28); height: Style.space(28); radius: Style.cornerRadius; color: modelData }
                        }
                      }
                    }
                  }

                  // Palette strip
                  Row {
                    Layout.fillWidth: true
                    visible: details.theme && details.theme.swatches.length > 0
                    spacing: 0
                    Repeater {
                      model: details.theme ? details.theme.swatches : []
                      Rectangle {
                        required property var modelData
                        required property int index
                        width: details.width / Math.max(1, details.theme.swatches.length)
                        height: Style.space(22)
                        color: modelData
                      }
                    }
                  }

                  GridLayout {
                    columns: 2
                    columnSpacing: Style.space(24)
                    rowSpacing: Style.space(6)
                    Layout.fillWidth: true

                    PlainText { text: strings.t("info.source"); color: root.secondaryForeground; font.pixelSize: Style.font.bodySmall }
                    PlainText { text: details.theme ? root.filterLabel("source", details.theme.kind) : ""; color: root.foreground; font.pixelSize: Style.font.bodySmall }
                    PlainText { text: strings.t("info.mode"); color: root.secondaryForeground; font.pixelSize: Style.font.bodySmall }
                    PlainText { text: details.theme ? root.filterLabel("mode", details.theme.mode) : ""; color: root.foreground; font.pixelSize: Style.font.bodySmall }
                    PlainText { text: strings.t("info.folder"); color: root.secondaryForeground; font.pixelSize: Style.font.bodySmall }
                    PlainText {
                      Layout.fillWidth: true; elide: Text.ElideMiddle
                      text: details.theme ? details.theme.dir.replace(root.homeDir, "~") : ""
                      color: root.foreground; font.pixelSize: Style.font.bodySmall
                    }
                    PlainText { visible: details.theme && details.theme.repo !== ""; text: strings.t("info.repo"); color: root.secondaryForeground; font.pixelSize: Style.font.bodySmall }
                    PlainText {
                      visible: details.theme && details.theme.repo !== ""
                      Layout.fillWidth: true; elide: Text.ElideMiddle
                      text: details.theme ? details.theme.repo.replace(/^https:\/\//, "") : ""
                      color: root.foreground; font.pixelSize: Style.font.bodySmall
                    }
                    PlainText {
                      visible: details.theme && root.updates[details.theme.slug] !== undefined
                      text: strings.t("info.updates"); color: root.secondaryForeground; font.pixelSize: Style.font.bodySmall
                    }
                    PlainText {
                      visible: details.theme && root.updates[details.theme.slug] !== undefined
                      readonly property int n: details.theme && root.updates[details.theme.slug] !== undefined ? root.updates[details.theme.slug] : 0
                      text: n > 0 ? strings.tn("behind", n).arg(OmarchyTheme.I18n.formatNumber(n)) : n === 0 ? strings.t("upToDateOne") : strings.t("checkFailed")
                      color: n > 0 ? "#f0a050" : root.foreground; font.pixelSize: Style.font.bodySmall
                    }
                  }
                }
              }
            }

            // Browse: card grid
            Item {
              anchors.fill: parent
              visible: root.activeTab === "browse"

              PlainText {
                anchors.centerIn: parent
                visible: root.browseView.length === 0
                text: catalogProc.running || !root.catalogLoaded ? strings.t("catalog.loading")
                  : root.catalogError !== "" && root.catalog.length === 0 ? root.catalogError : strings.t("empty")
                color: root.secondaryForeground
                font.pixelSize: Style.font.body
              }

              GridView {
                id: browseGrid
                anchors.fill: parent
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                readonly property int columns: Math.max(1, Math.floor(width / Style.space(270)))
                cellWidth: Math.floor(width / columns)
                cellHeight: cellWidth * 9 / 16 + Style.space(70)
                model: root.browseView
                currentIndex: root.browseIndex
                cacheBuffer: cellHeight * 2

                delegate: Item {
                  id: cell
                  required property var modelData
                  required property int index
                  readonly property var installed: Model.installedFor(modelData, root.installedIdx)
                  readonly property bool isSelected: index === root.browseIndex
                  readonly property bool isBusy: root.busyKind === "install" && root.busySlug === modelData.slug
                  width: browseGrid.cellWidth
                  height: browseGrid.cellHeight

                  Rectangle {
                    anchors.fill: parent
                    anchors.margins: Style.space(6)
                    radius: Style.cornerRadius
                    color: cell.isSelected ? OmarchyTheme.Color.menu.selectedBackground : Util.alpha(root.foreground, 0.03)
                    border.width: cell.isSelected ? Math.max(1, Style.space(2)) : 1
                    border.color: cell.isSelected ? root.accent : root.faint

                    MouseArea {
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: { keyCatcher.forceActiveFocus(); root.browseIndex = cell.index }
                      onDoubleClicked: { root.browseIndex = cell.index; root.installSelected() }
                    }

                    ColumnLayout {
                      anchors.fill: parent
                      anchors.margins: Style.space(8)
                      spacing: Style.space(6)

                      Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: width * 9 / 16
                        radius: Style.cornerRadius
                        clip: true
                        color: root.faint
                        Image {
                          id: cardImage
                          anchors.fill: parent
                          source: cell.modelData.preview
                          fillMode: Image.PreserveAspectCrop
                          asynchronous: true
                          cache: true
                          sourceSize.width: 600
                        }
                        PlainText {
                          anchors.centerIn: parent
                          visible: cardImage.status !== Image.Ready
                          text: cell.modelData.name.slice(0, 2).toUpperCase()
                          color: root.secondaryForeground
                          font.pixelSize: Style.font.displayLarge
                        }
                        Pill {
                          visible: cell.installed !== null
                          anchors.left: parent.left; anchors.top: parent.top; anchors.margins: Style.space(6)
                          text: "󰄬 " + strings.t("installed")
                          solid: true
                          tint: "#78c990"
                        }
                      }
                      RowLayout {
                        Layout.fillWidth: true
                        spacing: Style.space(6)
                        PlainText {
                          Layout.fillWidth: true
                          text: cell.modelData.name
                          elide: Text.ElideRight
                          color: cell.isSelected ? OmarchyTheme.Color.menu.selectedText : root.foreground
                          font.pixelSize: Style.font.body
                          font.bold: true
                        }
                        Button {
                          visible: cell.isSelected
                          iconText: cell.isBusy ? "󰑐" : cell.installed ? "󰸌" : "󰇚"
                          iconSpinning: cell.isBusy
                          text: cell.isBusy ? "" : cell.installed ? strings.t("apply") : strings.t("install")
                          bordered: true
                          active: true
                          enabled: !root.busy
                          fontSize: Style.font.caption
                          onClicked: root.installSelected()
                        }
                      }
                      PlainText {
                        Layout.fillWidth: true
                        text: cell.modelData.owner + "/" + cell.modelData.repo.split("/").pop()
                        elide: Text.ElideRight
                        color: root.secondaryForeground
                        font.pixelSize: Style.font.caption
                      }
                    }
                  }
                }
              }
            }
          }

          Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.faint }

          // ---- Hint bar ----
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(14)
            Repeater {
              model: root.activeTab === "installed"
                ? [["S", strings.t("filter.source")], ["M", strings.t("filter.mode")], ["P", strings.t("preview.label")], ["C", strings.t("checkUpdates")]]
                : [["A", strings.t("filter.availability")], ["S", strings.t("filter.sort")], ["O", strings.t("openRepo")]]
              Hint { required property var modelData; key: modelData[0]; label: modelData[1] }
            }
            Item { Layout.fillWidth: true }
            PlainText {
              visible: root.busy
              text: "󰑐 " + root.busyLabel()
              color: root.accent
              font.pixelSize: Style.font.caption
            }
            Repeater {
              model: root.activeTab === "installed"
                ? [["1", strings.t("tab.installed")], ["2", strings.t("tab.browse")],
                   ["↵", root.previewing ? strings.t("keep") : strings.t("apply")], ["U", strings.t("update")],
                   ["Del", strings.t("remove")], ["/", strings.t("search")],
                   ["Esc", root.previewing ? strings.t("revertClose") : strings.t("close")]]
                : [["1", strings.t("tab.installed")], ["2", strings.t("tab.browse")],
                   ["↵", strings.t("install")], ["/", strings.t("search")], ["Esc", strings.t("close")]]
              Hint { required property var modelData; key: modelData[0]; label: modelData[1] }
            }
          }
        }

        // ---- Toast ----
        Rectangle {
          id: toast
          property string message: ""
          property bool isError: false
          function show(text, error) { message = text; isError = error; shown = true; toastTimer.restart() }
          property bool shown: false
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(44)
          width: Math.min(toastText.implicitWidth + Style.space(32), parent.width - Style.space(40))
          height: toastText.implicitHeight + Style.space(18)
          radius: Style.cornerRadius
          color: OmarchyTheme.Color.menu.background
          border.width: 1
          border.color: isError ? root.urgent : root.accent
          opacity: shown ? 1 : 0
          scale: shown ? 1 : 0.97
          visible: opacity > 0
          Behavior on opacity { NumberAnimation { duration: Style.duration(toast.shown ? 180 : 120); easing.type: Easing.OutCubic } }
          Behavior on scale { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
          Timer { id: toastTimer; interval: 4000; onTriggered: toast.shown = false }
          PlainText {
            id: toastText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, toast.parent.width - Style.space(72))
            text: toast.message
            wrapMode: Text.Wrap
            color: toast.isError ? root.urgent : root.foreground
            font.pixelSize: Style.font.bodySmall
          }
        }
      }
    }
  }

  // ---- Small parts ---------------------------------------------------------------------

  // All plugin text is plain: names come from theme folders and a web page.
  component PlainText: Text {
    textFormat: Text.PlainText
    font.family: root.fontFamily
  }

  component Pill: Rectangle {
    property alias text: pillText.text
    property bool solid: false
    property color tint: root.accent
    implicitWidth: pillText.implicitWidth + Style.space(12)
    implicitHeight: pillText.implicitHeight + Style.space(4)
    radius: Style.cornerRadius
    color: solid ? Util.alpha(OmarchyTheme.Color.menu.background, 0.85) : Util.alpha(tint, 0.14)
    Text {
      id: pillText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      color: parent.tint
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  component FilterBox: ColumnLayout {
    id: fb
    property string label: ""
    property string value: ""
    signal cycle()
    spacing: Style.space(4)
    Layout.fillWidth: false
    Layout.preferredWidth: Style.space(170)
    Layout.maximumWidth: Style.space(170)
    Text {
      textFormat: Text.PlainText
      text: fb.label
      color: root.secondaryForeground
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: Style.space(32)
      radius: Style.cornerRadius
      color: fbMouse.containsMouse ? Util.alpha(root.foreground, 0.05) : "transparent"
      border.width: 1
      border.color: Util.alpha(root.foreground, 0.25)
      Text {
        anchors.left: parent.left; anchors.leftMargin: Style.space(10); anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: fb.value
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
      Text {
        anchors.right: parent.right; anchors.rightMargin: Style.space(10); anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "󰅀"
        color: root.secondaryForeground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
      MouseArea { id: fbMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: fb.cycle() }
    }
  }

  component Hint: Row {
    property string key: ""
    property string label: ""
    spacing: Style.space(4)
    Text {
      textFormat: Text.PlainText
      text: "[" + parent.key + "]"
      color: root.accent
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
    Text {
      textFormat: Text.PlainText
      text: parent.label.toUpperCase()
      color: root.secondaryForeground
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }
}

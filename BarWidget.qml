import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// The bar end of Theme Picker & Installer: a palette icon. Left click opens the panel
// (ThemeManagerPanel.qml) on the Installed tab, middle click on Browse, right click opens
// Omarchy's own theme switcher.
BarWidget {
  id: root
  moduleName: "io.github.youssofashraf.theme-manager"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string pluginId: "io.github.youssofashraf.theme-manager"
  property string currentSlug: ""

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme.name"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.currentSlug = String(text() || "").trim()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰏘"
    tooltipText: strings.t("tooltip").arg(root.currentSlug !== "" ? Model.displayName(root.currentSlug) : "—")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.bar.run("omarchy-theme-switcher")
      else if (mouseButton === Qt.MiddleButton) root.bar.run("omarchy-shell shell toggle " + root.pluginId + " '{\"tab\":\"browse\"}'")
      else root.bar.run("omarchy-shell shell toggle " + root.pluginId)
    }
  }
}

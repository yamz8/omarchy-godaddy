import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Godaddy.js" as Godaddy

// A GoDaddy account from the Omarchy bar. The icon counts down to the next
// domain that needs attention; the panel lists every domain by expiry, shows
// one domain's DNS records, and checks whether a name is free to register.
// It only ever reads: every call goes through bin/godaddy, which runs four
// read-only commands of GoDaddy's own CLI (gddy).
Panel {
  id: root

  moduleName: "yamz8.godaddy"
  ipcTarget: "yamz8.godaddy"
  // The IpcHandler below replaces the one Panel installs, so dns() and
  // check() can sit beside the stock open/close/toggle on the same target.
  manageIpc: false

  implicitWidth: barButton.implicitWidth
  implicitHeight: barButton.implicitHeight

  // md-web (U+F059F), from the Nerd Font the bar draws with.
  readonly property string icon: "\u{F059F}"
  readonly property string helperPath: decodeURIComponent(String(Qt.resolvedUrl("bin/godaddy")).replace(/^file:\/\//, ""))
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color selectedBackground: Commons.Color.menu.selectedBackground
  readonly property color selectedText: Commons.Color.menu.selectedText
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property int maxListHeight: Style.space(420)

  readonly property int warnDays: Math.max(1, Math.min(365, Math.round(Number(setting("warnDays", 30)) || 30)))
  readonly property bool alertAutoRenewing: setting("alertAutoRenewing", false) === true
  readonly property int refreshHours: Math.max(0, Math.min(48, Math.round(Number(setting("refreshHours", 12)) || 0)))

  // The domain list, as gddy last sent it; the days left are worked out from
  // nowMs, which moves on by the hour without asking GoDaddy again.
  property var rawDomains: []
  property real nowMs: Date.now()
  property real loadedAt: 0
  property string domainsErrorCode: ""
  property string domainsErrorMessage: ""
  readonly property var domains: Godaddy.normalizeDomains(root.rawDomains, root.nowMs)
  readonly property var summary: Godaddy.summarize(root.domains, root.warnDays, root.alertAutoRenewing)
  readonly property bool signedOut: root.domainsErrorCode === "SIGNED_OUT"
  readonly property bool missingCli: root.domainsErrorCode === "NO_GDDY"
  readonly property bool blocked: root.signedOut || root.missingCli

  property string view: "domains"
  property string query: ""
  property int selectedIndex: 0
  property string copiedText: ""

  property string dnsDomain: ""
  property var records: []
  property string dnsErrorCode: ""
  property string dnsErrorMessage: ""

  property string checkedDomain: ""
  property var availability: null
  property string availErrorCode: ""
  property string availErrorMessage: ""

  readonly property var dnsEntry: {
    for (var i = 0; i < root.domains.length; i++)
      if (root.domains[i].domain === root.dnsDomain)
        return root.domains[i];
    return null;
  }
  readonly property var visibleDomains: Godaddy.filterDomains(root.domains, root.query)
  readonly property var visibleRecords: Godaddy.filterRecords(root.records, root.query)
  readonly property var items: root.view === "domains" ? root.visibleDomains : root.view === "dns" ? root.visibleRecords : []

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function dateLabel(ms) {
    return new Date(ms).toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat);
  }

  function timeLabel(ms) {
    return new Date(ms).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat);
  }

  function daysLabel(days) {
    if (days === null)
      return strings.t("domain.noDate");
    if (days < 0)
      return strings.tn("days.ago", -days).arg(Commons.I18n.formatNumber(-days));
    if (days === 0)
      return strings.t("days.today");
    return strings.tn("days.in", days).arg(Commons.I18n.formatNumber(days));
  }

  function errorText(code, message) {
    var key = Godaddy.errorKey(code);
    return key === "error.generic" ? strings.t(key).arg(message !== "" ? message : code) : strings.t(key);
  }

  function tooltip() {
    if (root.missingCli)
      return strings.t("tooltip.noGddy");
    if (root.signedOut)
      return strings.t("tooltip.signedOut");
    var s = root.summary;
    if (s.mostUrgent)
      return strings.tn("tooltip.attention", s.attention.length).arg(Commons.I18n.formatNumber(s.attention.length)).arg(s.mostUrgent.domain).arg(root.daysLabel(s.mostUrgent.daysLeft));
    if (s.next)
      return strings.tn("tooltip.summary", s.count).arg(Commons.I18n.formatNumber(s.count)).arg(s.next.domain).arg(root.daysLabel(s.next.daysLeft));
    return strings.t("tooltip.idle");
  }

  function barLabel() {
    var entry = root.summary.mostUrgent;
    if (!entry)
      return "";
    return entry.daysLeft < 0 ? strings.t("bar.expired") : strings.t("bar.days").arg(Commons.I18n.formatNumber(entry.daysLeft));
  }

  function refreshDomains() {
    domainsRequest.start(["domains"]);
  }

  function refreshView() {
    if (root.view === "dns" && root.dnsDomain !== "")
      root.showDns(root.dnsDomain);
    else if (root.view === "available")
      root.checkAvailability();
    else
      root.refreshDomains();
  }

  function clearQuery() {
    root.query = "";
    // The field owns its text once typed in; clearing only the property would
    // leave it showing a filter that no longer applies.
    if (searchField)
      searchField.text = "";
    root.selectedIndex = 0;
    root.copiedText = "";
  }

  function setView(name) {
    if (root.view === name)
      return;
    root.view = name;
    root.clearQuery();
    searchField.forceActiveFocus();
  }

  function showDns(domain) {
    var name = String(domain || "").trim().toLowerCase();
    if (!Godaddy.validDomain(name))
      return;
    root.setView("dns");
    root.dnsDomain = name;
    root.records = [];
    root.dnsErrorCode = "";
    root.dnsErrorMessage = "";
    dnsRequest.start(["dns", name]);
  }

  function checkAvailability() {
    var name = Godaddy.domainFromInput(root.query);
    root.availability = null;
    root.availErrorMessage = "";
    if (name === "") {
      root.checkedDomain = "";
      root.availErrorCode = root.query.trim() === "" ? "" : "BAD_DOMAIN";
      return;
    }
    root.checkedDomain = name;
    root.availErrorCode = "";
    availRequest.start(["available", name]);
  }

  function moveSelection(delta) {
    if (root.items.length === 0)
      return;
    root.selectedIndex = Math.max(0, Math.min(root.items.length - 1, root.selectedIndex + delta));
    itemList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
  }

  function selectedItem() {
    return root.selectedIndex >= 0 && root.selectedIndex < root.items.length ? root.items[root.selectedIndex] : null;
  }

  // The value goes to wl-copy as its own argument after --, never through a
  // shell.
  function copy(value) {
    if (value === "")
      return;
    Quickshell.execDetached(["wl-copy", "--", value]);
    root.copiedText = value;
  }

  function activate(withControl) {
    var item = root.selectedItem();
    if (root.view === "available") {
      if (withControl && root.availability && root.availability.domain !== "")
        root.openUrl(Godaddy.searchUrl(root.availability.domain));
      else
        root.checkAvailability();
      return;
    }
    if (!item)
      return;
    if (root.view === "domains") {
      if (withControl)
        root.copy(item.domain);
      else
        root.showDns(item.domain);
    } else {
      root.copy(item.data);
    }
  }

  function openUrl(url) {
    Quickshell.execDetached(["omarchy-launch-browser", url]);
    root.close();
  }

  // The one path that may open a browser: a terminal the user sees, running
  // gddy's own sign-in, started by the user's click.
  function signIn() {
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "'" + root.helperPath + "' login"]);
    root.close();
  }

  function handleKey(event) {
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
    if (event.key === Qt.Key_Escape) {
      if (root.view === "dns")
        root.setView("domains");
      else
        root.close();
      return true;
    }
    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      root.switchPanel((event.modifiers & Qt.ShiftModifier) || event.key === Qt.Key_Backtab ? -1 : 1);
      return true;
    }
    if (ctrl && event.key === Qt.Key_1) {
      root.setView("domains");
      return true;
    }
    if (ctrl && event.key === Qt.Key_2) {
      root.setView("dns");
      return true;
    }
    if (ctrl && event.key === Qt.Key_3) {
      root.setView("available");
      return true;
    }
    if (ctrl && event.key === Qt.Key_R) {
      root.refreshView();
      return true;
    }
    if (event.key === Qt.Key_Down) {
      root.moveSelection(1);
      return true;
    }
    if (event.key === Qt.Key_Up) {
      root.moveSelection(-1);
      return true;
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.activate(ctrl);
      return true;
    }
    return false;
  }

  onOpenedChanged: {
    if (!root.opened) {
      dnsRequest.cancel();
      availRequest.cancel();
      return;
    }
    root.nowMs = Date.now();
    root.clearQuery();
    root.view = "domains";
    // The list is fetched again when the panel opens on a stale or failed
    // one, so signing in or installing gddy shows up on the next open.
    if (root.loadedAt === 0 || root.domainsErrorCode !== "" || Date.now() - root.loadedAt > 10 * 60 * 1000)
      root.refreshDomains();
    Qt.callLater(function () {
      searchField.forceActiveFocus();
    });
  }

  GddyRequest {
    id: domainsRequest

    helper: root.helperPath
    onSettled: function (envelope) {
      root.nowMs = Date.now();
      if (envelope.ok) {
        root.rawDomains = Array.isArray(envelope.data) ? envelope.data : [];
        root.loadedAt = Date.now();
        root.domainsErrorCode = "";
        root.domainsErrorMessage = "";
        return;
      }
      // Signed out or uninstalled leaves nothing to show; any other failure
      // keeps the last good list on screen under the error.
      if (envelope.code === "SIGNED_OUT" || envelope.code === "NO_GDDY") {
        root.rawDomains = [];
        root.loadedAt = 0;
      }
      root.domainsErrorCode = envelope.code;
      root.domainsErrorMessage = envelope.message;
    }
  }

  GddyRequest {
    id: dnsRequest

    helper: root.helperPath
    onSettled: function (envelope) {
      if (envelope.ok) {
        root.records = Godaddy.normalizeRecords(envelope.data);
        return;
      }
      root.dnsErrorCode = envelope.code;
      root.dnsErrorMessage = envelope.message;
    }
  }

  GddyRequest {
    id: availRequest

    helper: root.helperPath
    onSettled: function (envelope) {
      var result = envelope.ok ? Godaddy.normalizeAvailability(envelope.data) : null;
      if (result) {
        root.availability = result;
        return;
      }
      root.availErrorCode = envelope.ok ? "UNREADABLE" : envelope.code;
      root.availErrorMessage = envelope.ok ? "" : envelope.message;
    }
  }

  // The background refresh, and the only thing that reaches GoDaddy without
  // the panel open: one domain list every refreshHours. 0 turns it off.
  Timer {
    interval: Math.max(1, root.refreshHours) * 3600 * 1000
    running: root.refreshHours > 0
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refreshDomains()
  }

  // Moves the day counts along by the hour. No process, no network; it runs
  // only while there is a list to count down.
  Timer {
    interval: 3600 * 1000
    running: root.rawDomains.length > 0
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  IpcHandler {
    target: root.ipcTarget

    function open(): void {
      root.open();
    }
    function close(): void {
      root.close();
    }
    function show(): void {
      root.open();
    }
    function hide(): void {
      root.close();
    }
    function toggle(): void {
      root.toggle();
    }
    //   omarchy-shell yamz8.godaddy dns example.com
    function dns(domain: string): string {
      if (!Godaddy.validDomain(String(domain || "").trim().toLowerCase()))
        return "not a domain";
      root.open();
      Qt.callLater(function () {
        root.showDns(domain);
      });
      return "ok";
    }
    //   omarchy-shell yamz8.godaddy check brand.com
    function check(domain: string): string {
      root.open();
      Qt.callLater(function () {
        root.setView("available");
        searchField.text = String(domain || "").trim();
        root.checkAvailability();
      });
      return "ok";
    }
  }

  BarIconButton {
    id: barButton

    anchors.fill: parent
    bar: root.bar
    text: root.icon
    active: root.summary.attention.length > 0
    labelText: root.barLabel()
    tooltipText: root.tooltip()
    onPressed: function (mouseButton) {
      if (mouseButton === Qt.RightButton)
        root.openUrl(Godaddy.PORTFOLIO_URL);
      else
        root.toggle();
    }
  }

  KeyboardPanel {
    id: popout

    anchorItem: barButton
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: searchField
    contentWidth: popout.fittedContentWidth(Style.space(680))
    contentHeight: popout.fittedContentHeight(content.implicitHeight, Style.space(820))

    Column {
      id: content

      width: parent.width
      spacing: Style.space(12)

      PanelHero {
        width: parent.width
        title: strings.t("hero.title")
        meta: root.missingCli ? strings.t("hero.noGddy") : root.signedOut ? strings.t("hero.signedOut") : root.loadedAt === 0 ? strings.t("hero.loading") : strings.tn("hero.meta", root.domains.length).arg(Commons.I18n.formatNumber(root.domains.length)).arg(root.timeLabel(root.loadedAt))
        foreground: root.foreground
        fontFamily: root.fontFamily

        iconComponent: Component {
          Text {
            text: root.icon
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
          }
        }

        trailingControl: Component {
          Row {
            spacing: Style.spacing.sm

            Button {
              text: strings.t("button.refresh")
              bordered: true
              enabled: !root.blocked
              opacity: enabled ? 1 : 0.45
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              onClicked: root.refreshView()
            }
            Button {
              text: strings.t("button.openGoDaddy")
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              onClicked: root.openUrl(Godaddy.PORTFOLIO_URL)
            }
          }
        }
      }

      ButtonGroup {
        id: tabs

        visible: !root.blocked
        options: [
          {
            value: "domains",
            label: strings.t("tab.domains"),
            tooltip: strings.t("tab.domains.tip")
          },
          {
            value: "dns",
            label: strings.t("tab.dns"),
            tooltip: strings.t("tab.dns.tip")
          },
          {
            value: "available",
            label: strings.t("tab.available"),
            tooltip: strings.t("tab.available.tip")
          }
        ]
        value: root.view
        foreground: root.foreground
        background: "transparent"
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        focusable: false
        onChanged: function (value) {
          root.setView(value);
        }
      }

      Row {
        width: parent.width
        visible: !root.blocked
        spacing: Style.spacing.sm

        TextField {
          id: searchField

          width: parent.width - (checkButton.visible ? checkButton.width + parent.spacing : 0)
          foreground: root.foreground
          placeholderText: strings.t("placeholder." + root.view)
          text: root.query
          onTextChanged: {
            root.query = text;
            root.selectedIndex = 0;
            root.copiedText = "";
          }
          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function (event) {
            if (root.handleKey(event))
              event.accepted = true;
          }
        }

        Button {
          id: checkButton

          visible: root.view === "available"
          width: Math.max(Style.space(88), implicitWidth)
          text: availRequest.busy ? strings.t("button.checking") : strings.t("button.check")
          bordered: true
          selected: true
          enabled: root.query.trim() !== "" && !availRequest.busy
          opacity: enabled ? 1 : 0.45
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          onClicked: root.checkAvailability()
        }
      }

      PanelSeparator {
        width: parent.width
        visible: !root.blocked
        foreground: root.foreground
      }

      // Section header: what the list below holds, and how much of it shows.
      Item {
        width: parent.width
        visible: !root.blocked && (root.view === "domains" ? root.domains.length > 0 : root.view === "dns" ? root.dnsDomain !== "" : root.availability !== null)
        implicitHeight: visible ? Math.max(sectionHeader.implicitHeight, sectionMeta.implicitHeight) : 0

        PanelSectionHeader {
          id: sectionHeader

          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: root.view === "domains" ? strings.t("section.domains") : root.view === "dns" ? strings.t("section.records").arg(root.dnsDomain.toUpperCase()) : strings.t("section.result")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Text {
          id: sectionMeta

          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: root.view === "domains" ? (root.summary.attention.length > 0 ? strings.tn("count.attention", root.summary.attention.length).arg(Commons.I18n.formatNumber(root.summary.attention.length)) + "  ·  " : "") + strings.t("count.shown").arg(Commons.I18n.formatNumber(root.visibleDomains.length)).arg(Commons.I18n.formatNumber(root.domains.length)) : root.view === "dns" && root.records.length > 0 ? strings.t("count.shown").arg(Commons.I18n.formatNumber(root.visibleRecords.length)).arg(Commons.I18n.formatNumber(root.records.length)) : ""
          textFormat: Text.PlainText
          color: root.foreground
          opacity: 0.48
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      // A domain pointed at other nameservers still has a zone at GoDaddy,
      // but it is not the one anybody resolves from.
      Text {
        width: parent.width
        visible: !root.blocked && root.view === "dns" && root.dnsEntry !== null && !root.dnsEntry.goDaddyDns
        text: strings.t("dns.elsewhere")
        textFormat: Text.PlainText
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      ListView {
        id: itemList

        width: parent.width
        height: visible ? Math.min(contentHeight, root.maxListHeight) : 0
        visible: !root.blocked && root.items.length > 0
        clip: true
        model: root.items
        currentIndex: root.selectedIndex
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
          id: row

          required property var modelData
          required property int index
          readonly property bool selected: index === root.selectedIndex
          readonly property color ink: selected ? root.selectedText : root.foreground
          readonly property bool isDomain: root.view === "domains"
          readonly property bool attention: isDomain && Godaddy.needsAttention(modelData, root.warnDays, root.alertAutoRenewing)

          width: ListView.view.width
          height: body.implicitHeight + Style.space(18)
          radius: Style.cornerRadius / 2
          color: selected ? root.selectedBackground : "transparent"

          Rectangle {
            anchors {
              left: parent.left
              right: parent.right
              bottom: parent.bottom
            }
            visible: row.index < root.items.length - 1 && !row.selected
            height: 1
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)
          }

          Column {
            id: body

            anchors {
              left: parent.left
              right: parent.right
              verticalCenter: parent.verticalCenter
              leftMargin: Style.spacing.rowPaddingX
              rightMargin: Style.spacing.rowPaddingX
            }
            spacing: Style.space(3)

            Item {
              width: parent.width
              implicitHeight: Math.max(primary.implicitHeight, trailing.implicitHeight)

              Text {
                id: primary

                anchors {
                  left: parent.left
                  right: trailing.left
                  top: parent.top
                  rightMargin: Style.space(12)
                }
                text: row.isDomain ? row.modelData.domain : row.modelData.type + "   " + row.modelData.name
                textFormat: Text.PlainText
                color: row.ink
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                id: trailing

                anchors.right: parent.right
                anchors.top: parent.top
                text: row.isDomain ? root.daysLabel(row.modelData.daysLeft) : row.modelData.ttl !== null ? strings.t("dns.ttl").arg(Commons.I18n.formatNumber(row.modelData.ttl)) : ""
                textFormat: Text.PlainText
                color: row.attention && !row.selected ? root.urgent : row.ink
                opacity: row.attention ? 1 : 0.66
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: row.attention
              }
            }

            Text {
              width: parent.width
              text: row.isDomain ? (row.modelData.expiresAt !== null ? strings.t("domain.expires").arg(root.dateLabel(row.modelData.expiresAt)) : strings.t("domain.noDate")) + "  ·  " + (row.modelData.autoRenew ? strings.t("domain.autoRenew") : strings.t("domain.manual")) + (row.modelData.goDaddyDns ? "" : "  ·  " + strings.t("domain.dnsElsewhere")) : (row.modelData.priority !== null ? strings.t("dns.priority").arg(Commons.I18n.formatNumber(row.modelData.priority)) + "  ·  " : "") + row.modelData.data
              textFormat: Text.PlainText
              color: row.ink
              opacity: 0.58
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onEntered: root.selectedIndex = row.index
            onClicked: function (mouse) {
              root.selectedIndex = row.index;
              root.activate(mouse.button === Qt.RightButton);
            }
          }
        }
      }

      // The availability answer: a verdict, then a price per term.
      Column {
        width: parent.width
        visible: !root.blocked && root.view === "available" && root.availability !== null
        spacing: Style.space(6)

        Text {
          width: parent.width
          text: root.availability ? strings.t(root.availability.available ? "available.yes" : "available.no").arg(root.availability.domain) : ""
          textFormat: Text.PlainText
          color: root.availability && root.availability.available ? root.accent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          visible: root.availability !== null && !root.availability.definitive
          text: strings.t("available.estimate")
          textFormat: Text.PlainText
          color: root.foreground
          opacity: 0.5
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        Repeater {
          model: root.availability && root.availability.available ? root.availability.terms : []

          delegate: Item {
            required property var modelData

            width: parent.width
            implicitHeight: Math.max(termLabel.implicitHeight, termPrice.implicitHeight) + Style.space(6)

            Text {
              id: termLabel

              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              text: strings.tn("available.term", modelData.period).arg(Commons.I18n.formatNumber(modelData.period))
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }

            Text {
              id: termPrice

              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: strings.t("available.price").arg(Commons.I18n.formatNumber(modelData.price, 2)).arg(root.availability.currency) + (modelData.renewal !== null ? "  ·  " + strings.t("available.renews").arg(Commons.I18n.formatNumber(modelData.renewal, 2)).arg(root.availability.currency) : "")
              textFormat: Text.PlainText
              color: root.foreground
              opacity: 0.72
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }

        Item {
          width: parent.width
          visible: root.availability !== null && root.availability.available
          implicitHeight: visible ? Math.max(feesNote.implicitHeight, registerButton.implicitHeight) : 0

          Text {
            id: feesNote

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("available.fees")
            textFormat: Text.PlainText
            color: root.foreground
            opacity: 0.46
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          Button {
            id: registerButton

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("available.register")
            bordered: true
            foreground: root.foreground
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            onClicked: root.openUrl(Godaddy.searchUrl(root.availability.domain))
          }
        }
      }

      // Everything that isn't a list: loading, empty, errors, and the two
      // states that block the whole panel.
      BorderSurface {
        id: stateCard

        readonly property bool loading: root.view === "domains" ? domainsRequest.busy && root.domains.length === 0 : root.view === "dns" ? dnsRequest.busy : availRequest.busy
        readonly property string errorCode: root.blocked ? root.domainsErrorCode : root.view === "domains" ? root.domainsErrorCode : root.view === "dns" ? root.dnsErrorCode : root.availErrorCode
        readonly property string errorMessage: root.view === "dns" ? root.dnsErrorMessage : root.view === "available" ? root.availErrorMessage : root.domainsErrorMessage
        readonly property string title: root.missingCli ? strings.t("error.noGddy.title") : root.signedOut ? strings.t("error.signedOut.title") : loading ? strings.t("state.loading") : errorCode !== "" ? strings.t("error.title") : root.view === "domains" ? (root.domains.length === 0 ? strings.t("state.noDomains") : strings.t("state.noMatch")) : root.view === "dns" ? (root.dnsDomain === "" ? strings.t("dns.pick") : root.records.length === 0 ? strings.t("dns.empty") : strings.t("dns.noMatch")) : strings.t("available.hint")
        readonly property string detail: root.missingCli ? strings.t("error.noGddy") : root.signedOut ? strings.t("error.signedOut") : loading || errorCode === "" ? "" : root.errorText(errorCode, errorMessage)

        width: parent.width
        visible: root.blocked || errorCode !== "" || (root.view === "available" ? root.availability === null : root.items.length === 0 || (loading && root.view === "dns"))
        implicitHeight: visible ? stateColumn.implicitHeight + Style.space(36) : 0
        color: Style.controlFill(false, false, root.foreground, root.accent)
        borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
        radius: Style.cornerRadius

        Column {
          id: stateColumn

          width: parent.width - Style.space(40)
          anchors.centerIn: parent
          spacing: Style.space(8)

          Text {
            width: parent.width
            text: stateCard.title
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.bold: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
          }

          Text {
            width: parent.width
            visible: text !== ""
            text: stateCard.detail
            textFormat: Text.PlainText
            color: root.foreground
            opacity: 0.56
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
          }

          Button {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.blocked
            text: root.missingCli ? strings.t("button.install") : strings.t("button.signIn")
            bordered: true
            selected: true
            foreground: root.foreground
            accent: root.accent
            fontFamily: root.fontFamily
            onClicked: root.missingCli ? root.openUrl(Godaddy.CLI_SETUP_URL) : root.signIn()
          }
        }
      }

      PanelSeparator {
        width: parent.width
        foreground: root.foreground
      }

      Item {
        width: parent.width
        implicitHeight: Math.max(footerNote.implicitHeight, keyHints.implicitHeight)

        Text {
          id: footerNote

          anchors.left: parent.left
          anchors.right: keyHints.left
          anchors.rightMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          text: root.copiedText !== "" ? strings.t("copied").arg(root.copiedText) : root.view === "available" && root.availability !== null && root.checkedDomain !== Godaddy.domainFromInput(root.query) ? strings.t("available.changed") : strings.t("footer.readOnly")
          textFormat: Text.PlainText
          color: root.foreground
          opacity: root.copiedText !== "" ? 0.8 : 0.46
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }

        Text {
          id: keyHints

          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          visible: !root.blocked
          text: strings.t("hints." + root.view)
          textFormat: Text.PlainText
          color: root.foreground
          opacity: 0.32
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}

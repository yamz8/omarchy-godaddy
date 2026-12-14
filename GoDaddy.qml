import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Godaddy.js" as Godaddy

// A GoDaddy account from the Omarchy bar. The icon counts down to the next
// domain that needs attention. The panel has two tabs, the way the Basecamp
// plugin does: SEARCH checks whether a domain is free to register and lists
// other endings, with a filter like GoDaddy's own; MY DOMAINS lists every
// domain by expiry, and a domain opens to its renewal, nameservers and DNS
// records.
// It only ever reads: every call goes through bin/godaddy, which runs five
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

  readonly property string helperPath: decodeURIComponent(String(Qt.resolvedUrl("bin/godaddy")).replace(/^file:\/\//, ""))
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  // Secondary text: part of the way from the text colour to the panel's
  // background. Qt.darker would do the same on a dark theme but turn dark
  // text blacker on a light one, so the labels outweighed the values.
  readonly property color dim: Util.mix(root.foreground, Commons.Color.popups.background, 0.42)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property bool rtl: Commons.I18n.rightToLeft

  // The built-in menu's back arrow, at heading size; the rest are Nerd Font
  // glyphs from the Material Design set, as the built-in panels use.
  readonly property string glyphBack: root.rtl ? "→" : "←"
  readonly property string glyphRefresh: "\u{F0450}"
  readonly property string glyphOpen: "\u{F03CC}"
  readonly property string glyphSettings: "\u{F0493}"
  readonly property string glyphClose: "\u{F0156}"
  readonly property string glyphFilter: "\u{F1542}"
  readonly property string glyphCopy: "\u{F018F}"
  readonly property string glyphCopied: "\u{F012C}"
  readonly property string glyphAvailable: "\u{F05E1}"
  readonly property string glyphTaken: "\u{F015A}"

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

  // "search" or "mine"; and the page shown: the tab's "list", one domain's
  // "domain" page, or "settings". Esc leaves the last two.
  property string tab: "mine"
  property string page: "list"
  property string query: ""
  // -1 until the keyboard or the mouse picks a row.
  property int selectedIndex: -1
  readonly property var visibleDomains: root.blocked ? [] : Godaddy.filterDomains(root.domains, root.query)

  property string domainName: ""
  property var records: []
  property string recordQuery: ""
  property int recordIndex: -1
  property string dnsErrorCode: ""
  property string dnsErrorMessage: ""
  readonly property var visibleRecords: Godaddy.filterRecords(root.records, root.recordQuery)
  readonly property var domainEntry: {
    for (var i = 0; i < root.domains.length; i++)
      if (root.domains[i].domain === root.domainName)
        return root.domains[i];
    return null;
  }
  // A domain on someone else's nameservers may have no zone at GoDaddy at
  // all; that is expected, not an error.
  readonly property bool dnsElsewhere: root.domainEntry !== null && !root.domainEntry.goDaddyDns
  readonly property bool zoneElsewhere: root.dnsElsewhere && root.dnsErrorCode === "ZONE_NOT_FOUND"

  // SEARCH: the exact domain asked about, and other endings for its name.
  property string searchText: ""
  property string checkedDomain: ""
  property var availability: null
  property string availErrorCode: ""
  property string availErrorMessage: ""
  readonly property bool checkedOwned: root.checkedDomain !== "" && Godaddy.ownsDomain(root.domains, root.checkedDomain)
  readonly property var checkedTerm: {
    if (!root.availability || root.availability.terms.length === 0)
      return null;
    for (var i = 0; i < root.availability.terms.length; i++)
      if (root.availability.terms[i].period === 1)
        return root.availability.terms[i];
    return root.availability.terms[0];
  }

  property string seed: ""
  property var suggestions: []
  property string suggestErrorCode: ""
  property string suggestErrorMessage: ""
  property int suggestIndex: -1
  readonly property var arranged: Godaddy.arrangeSuggestions(root.suggestions, root.seed, root.sortMode, root.similarNames, root.checkedDomain)

  // While GoDaddy answers, SEARCH keeps the shape its answer will have: the
  // domain's card with a spinner and placeholder prices, and placeholder rows
  // for the other endings. Nothing jumps when the answer lands.
  // Both read the search's own state rather than the process's: a process
  // reports it is running a moment after it is asked to, which would flash
  // the hint between the question and the placeholders.
  readonly property bool checking: root.checkedDomain !== "" && root.availability === null && root.availErrorCode === ""
  property bool suggestPending: false
  // A domain picked from More options arrives with what the suggestion said
  // (price, renewal). The card shows it at once while the full registry check
  // confirms it: suggestions are GoDaddy's estimate, the check is the answer.
  property var pickedHint: null
  readonly property bool confirming: root.checking && root.pickedHint !== null && root.pickedHint.domain === root.checkedDomain
  // The confirmed price replaces the suggested one in place, without a fade.
  property bool priceSteady: false
  readonly property bool suggestLoading: root.suggestPending && root.seed !== "" && root.arranged.length === 0
  readonly property string glyphChecking: "\u{F0996}"
  // How visible the placeholders are; it pulses only while something loads.
  property real skeletonOpacity: 0.1
  // The card's verdict (icon, status, price) fades in when it arrives.
  property real verdictReveal: 1

  SequentialAnimation on skeletonOpacity {
    running: root.opened && (root.checking || root.suggestLoading) && !Style.reduceMotion
    loops: Animation.Infinite

    NumberAnimation {
      to: 0.2
      duration: Style.duration(650)
      easing.type: Easing.InOutSine
    }

    NumberAnimation {
      to: 0.1
      duration: Style.duration(650)
      easing.type: Easing.InOutSine
    }
  }

  NumberAnimation {
    id: verdictFade

    target: root
    property: "verdictReveal"
    from: 0
    to: 1
    duration: Style.duration(180)
    easing.type: Easing.OutCubic
  }

  // The search filter. It outlives the panel closing, as GoDaddy's does.
  property bool filterOpen: false
  property string sortMode: "recommended"
  property bool similarNames: true
  property var tldFilter: Godaddy.DEFAULT_TLDS.slice()
  property bool tldsChanged: false
  readonly property bool filtersCustom: root.sortMode !== "recommended" || !root.similarNames || root.tldFilter.join(",") !== Godaddy.DEFAULT_TLDS.join(",")

  // The filter's keyboard cursor, as the kit's panels keep theirs: off until
  // an arrow key or the mouse moves it, then one highlight on one control.
  // Sections run top to bottom; Clear only while there are endings to clear.
  readonly property var sortModes: ["recommended", "price"]
  property bool filterCursor: false
  property string filterSection: "sort"
  property int filterIndex: 0
  readonly property var filterSections: root.tldFilter.length > 0 ? ["sort", "clear", "endings", "similar", "done"] : ["sort", "endings", "similar", "done"]

  onFilterOpenChanged: {
    root.filterCursor = false;
    root.filterSection = "sort";
    root.filterIndex = 0;
  }

  // The sign-in, as gddy reports it, for the settings page.
  property var account: null

  // What an IPC command asked for, run once the panel has opened and reset,
  // so the reset cannot undo it.
  property var pendingAction: null

  function whenOpen(action) {
    if (root.opened) {
      action();
      return;
    }
    root.pendingAction = action;
    root.open();
  }

  // A short confirmation after a copy, shown in place of a subtitle.
  property string flash: ""
  // The value copied last, while its confirmation shows: the domain row
  // that copied it turns its copy icon into a check.
  property string copiedValue: ""

  // An action button pads its glyph on every side; these measure how far the
  // ink sits inside the button, so edge buttons can be pulled out by that much
  // and their glyphs line up with the content edge like the mark does.
  TextMetrics {
    id: syncMetrics
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
    text: root.glyphRefresh
  }
  TextMetrics {
    id: backMetrics
    font.family: root.fontFamily
    font.pixelSize: Style.font.heading
    text: root.glyphBack
  }
  function inkInset(buttonWidth, metrics) {
    return Math.max(0, Math.round((buttonWidth - metrics.tightBoundingRect.width) / 2));
  }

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

  function money(value, currency) {
    return strings.t("available.price").arg(Commons.I18n.formatNumber(value, 2)).arg(currency);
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

  // The compact count a domain row ends with: "9d", "today", "expired".
  function daysShort(days) {
    if (days === null)
      return "";
    if (days < 0)
      return strings.t("days.expiredShort");
    if (days === 0)
      return strings.t("days.today");
    return strings.t("bar.days").arg(Commons.I18n.formatNumber(days));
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

  function heroMeta() {
    if (root.missingCli)
      return strings.t("hero.noGddy");
    if (root.signedOut)
      return strings.t("hero.signedOut");
    if (root.loadedAt === 0)
      return strings.t("hero.loading");
    return strings.tn("hero.meta", root.domains.length).arg(Commons.I18n.formatNumber(root.domains.length)).arg(root.timeLabel(root.loadedAt));
  }

  // What the tab row says on its trailing edge about MY DOMAINS.
  function countLabel() {
    if (root.domains.length === 0)
      return "";
    if (root.query.trim() !== "")
      return strings.t("count.shown").arg(Commons.I18n.formatNumber(root.visibleDomains.length)).arg(Commons.I18n.formatNumber(root.domains.length));
    if (root.summary.attention.length > 0)
      return strings.tn("count.attention", root.summary.attention.length).arg(Commons.I18n.formatNumber(root.summary.attention.length));
    return Commons.I18n.formatNumber(root.domains.length);
  }

  function domainMeta() {
    var entry = root.domainEntry;
    if (!entry || entry.expiresAt === null)
      return strings.t("domain.noDate");
    return strings.t("domain.expiresIn").arg(root.dateLabel(entry.expiresAt)).arg(root.daysLabel(entry.daysLeft));
  }

  // A domain row's second line: the expiry date, then only what is unusual.
  // Auto-renew is the norm, so it goes unsaid; manual renewal and DNS hosted
  // elsewhere are worth a word.
  function rowDetail(entry) {
    var parts = [entry.expiresAt !== null ? root.dateLabel(entry.expiresAt) : strings.t("domain.noDate")];
    if (!entry.autoRenew)
      parts.push(strings.t("domain.manual"));
    if (!entry.goDaddyDns)
      parts.push(strings.t("domain.dnsElsewhere"));
    return parts.join(" · ");
  }

  function statusLabel(status) {
    var value = String(status || "").toLowerCase().replace(/_/g, " ");
    return value === "" ? strings.t("domain.unknown") : value.charAt(0).toUpperCase() + value.slice(1);
  }

  function refreshDomains() {
    domainsRequest.start(["domains"]);
  }

  function refreshPage() {
    if (root.page === "settings")
      root.refreshDomains();
    else if (root.tab === "search")
      root.runSearch(root.searchText);
    else if (root.page === "domain")
      root.loadRecords();
    else
      root.refreshDomains();
  }

  function clearField() {
    // The field owns its text once typed in; clearing only the property would
    // leave it showing text that no longer applies.
    if (searchField.text !== "")
      searchField.text = "";
    root.query = "";
    root.searchText = "";
    root.selectedIndex = -1;
    root.suggestIndex = -1;
  }

  function clearSearch() {
    availRequest.cancel();
    suggestRequest.cancel();
    root.availability = null;
    root.availErrorCode = "";
    root.checkedDomain = "";
    root.pickedHint = null;
    root.seed = "";
    root.suggestions = [];
    root.suggestErrorCode = "";
    root.suggestIndex = -1;
    root.suggestPending = false;
  }

  function clearRecordQuery() {
    root.recordQuery = "";
    if (recordField.text !== "")
      recordField.text = "";
    root.recordIndex = -1;
  }

  function focusPage() {
    Qt.callLater(function () {
      if (root.page !== "list")
        pageKeys.forceActiveFocus();
      else if (searchField.visible)
        searchField.forceActiveFocus();
      else
        pageKeys.forceActiveFocus();
    });
  }

  function setTab(name) {
    if (root.tab === name && root.page === "list")
      return;
    root.tab = name;
    root.page = "list";
    root.flash = "";
    root.filterOpen = false;
    dnsRequest.cancel();
    root.clearField();
    root.focusPage();
  }

  function goHome() {
    root.page = "list";
    dnsRequest.cancel();
    root.flash = "";
    root.focusPage();
  }

  function openDomain(domain) {
    var name = String(domain || "").trim().toLowerCase();
    if (!Godaddy.validDomain(name))
      return;
    root.tab = "mine";
    root.domainName = name;
    root.clearRecordQuery();
    root.flash = "";
    root.page = "domain";
    root.loadRecords();
    root.focusPage();
  }

  function openSettings() {
    root.filterOpen = false;
    root.flash = "";
    root.page = "settings";
    accountRequest.start(["account"]);
    root.focusPage();
  }

  function warnLabel() {
    var days = strings.tn("settings.warnDays", root.warnDays).arg(Commons.I18n.formatNumber(root.warnDays));
    return root.alertAutoRenewing ? days : strings.t("settings.manualOnly").arg(days);
  }

  function loadRecords() {
    root.records = [];
    root.dnsErrorCode = "";
    root.dnsErrorMessage = "";
    dnsRequest.start(["dns", root.domainName]);
  }

  // The exact domain asked about.
  function runCheck(input) {
    var name = Godaddy.domainFromInput(input);
    root.availability = null;
    root.availErrorMessage = "";
    root.pickedHint = null;
    root.checkedDomain = name;
    if (name === "") {
      availRequest.cancel();
      root.availErrorCode = String(input || "").trim() === "" ? "" : "BAD_DOMAIN";
      return;
    }
    root.availErrorCode = "";
    availRequest.start(["available", name]);
  }

  // Other endings for the name, through the filter's endings.
  function runSuggest() {
    root.suggestions = [];
    root.suggestErrorCode = "";
    root.suggestErrorMessage = "";
    root.suggestIndex = -1;
    root.tldsChanged = false;
    if (root.seed === "") {
      suggestRequest.cancel();
      root.suggestPending = false;
      return;
    }
    root.suggestPending = true;
    suggestRequest.start(["suggest", root.seed].concat(root.tldFilter));
  }

  function runSearch(input) {
    root.filterOpen = false;
    root.runCheck(input);
    root.seed = Godaddy.seedName(input);
    root.runSuggest();
  }

  // A suggestion becomes the domain checked; its list stays. What the list
  // said about it shows until the check confirms it.
  function pickSuggestion(domain) {
    var hint = null;
    for (var i = 0; i < root.arranged.length; i++)
      if (root.arranged[i].domain === domain)
        hint = root.arranged[i];
    searchField.text = domain;
    root.suggestIndex = -1;
    root.runCheck(domain);
    if (hint !== null && root.checkedDomain === domain)
      root.pickedHint = {
        domain: domain,
        price: hint.price,
        renewal: hint.renewal,
        currency: hint.currency
      };
    suggestList.positionViewAtBeginning();
  }

  function toggleTld(tld) {
    var next = [];
    var on = root.tldFilter.indexOf(tld) < 0;
    for (var i = 0; i < Godaddy.TLD_CHOICES.length; i++) {
      var choice = Godaddy.TLD_CHOICES[i];
      if (choice === tld ? on : root.tldFilter.indexOf(choice) >= 0)
        next.push(choice);
    }
    root.tldFilter = next;
    root.tldsChanged = true;
  }

  function clearTlds() {
    if (root.tldFilter.length === 0)
      return;
    root.tldFilter = [];
    root.tldsChanged = true;
  }

  // Closing the filter applies it: new endings ask GoDaddy again; sort and
  // similar names only rearrange what is already here.
  function closeFilter() {
    root.filterOpen = false;
    if (root.tldsChanged && root.seed !== "")
      root.runSuggest();
    root.focusPage();
  }

  function filterCount(section) {
    if (section === "sort")
      return root.sortModes.length;
    if (section === "endings")
      return Godaddy.TLD_CHOICES.length;
    return 1;
  }

  function hasFilterCursor(section, index) {
    return root.filterOpen && root.filterCursor && root.filterSection === section && root.filterIndex === index;
  }

  function setFilterCursor(section, index) {
    root.filterSection = section;
    root.filterIndex = index;
    root.filterCursor = true;
  }

  // Up and Down: the line of endings above or below, nearest by position,
  // and past the first or last line the section before or after.
  function moveFilterLine(delta) {
    if (!root.filterCursor) {
      root.setFilterCursor("sort", Math.max(0, root.sortModes.indexOf(root.sortMode)));
      return;
    }
    if (root.filterSection === "endings") {
      var here = endingChips.itemAt(root.filterIndex);
      var best = -1;
      var bestLine = 0;
      var bestGap = 0;
      for (var i = 0; here && i < endingChips.count; i++) {
        var chip = endingChips.itemAt(i);
        var line = chip.y - here.y;
        if (delta > 0 ? line <= 0 : line >= 0)
          continue;
        var gap = Math.abs(chip.x + chip.width / 2 - (here.x + here.width / 2));
        if (best < 0 || Math.abs(line) < Math.abs(bestLine) || (line === bestLine && gap < bestGap)) {
          best = i;
          bestLine = line;
          bestGap = gap;
        }
      }
      if (best >= 0) {
        root.filterIndex = best;
        return;
      }
    }
    var at = root.filterSections.indexOf(root.filterSection);
    var next = Math.max(0, Math.min(root.filterSections.length - 1, at + delta));
    if (next === at)
      return;
    var section = root.filterSections[next];
    var index = 0;
    if (section === "sort")
      index = Math.max(0, root.sortModes.indexOf(root.sortMode));
    else if (section === "endings" && delta < 0)
      index = Godaddy.TLD_CHOICES.length - 1;
    root.setFilterCursor(section, index);
  }

  function moveFilterItem(delta) {
    if (!root.filterCursor) {
      root.moveFilterLine(1);
      return;
    }
    root.filterIndex = Math.max(0, Math.min(root.filterCount(root.filterSection) - 1, root.filterIndex + delta));
  }

  function pressFilter() {
    if (!root.filterCursor)
      return;
    var section = root.filterSection;
    if (section === "sort")
      root.sortMode = root.sortModes[root.filterIndex];
    else if (section === "clear") {
      root.clearTlds();
      root.setFilterCursor("endings", 0);
    } else if (section === "endings")
      root.toggleTld(Godaddy.TLD_CHOICES[root.filterIndex]);
    else if (section === "similar")
      root.similarNames = !root.similarNames;
    else if (section === "done")
      root.closeFilter();
  }

  function toggleFilter() {
    if (root.page !== "list" || root.tab !== "search" || root.blocked)
      return;
    if (root.filterOpen)
      root.closeFilter();
    else
      root.filterOpen = true;
  }

  // The filter's keys, while it is open. Enter and Esc close it as before.
  function handleFilterKey(event) {
    var forward = root.rtl ? Qt.Key_Left : Qt.Key_Right;
    var backward = root.rtl ? Qt.Key_Right : Qt.Key_Left;
    if (event.key === Qt.Key_Down)
      root.moveFilterLine(1);
    else if (event.key === Qt.Key_Up)
      root.moveFilterLine(-1);
    else if (event.key === forward)
      root.moveFilterItem(1);
    else if (event.key === backward)
      root.moveFilterItem(-1);
    else if (event.key === Qt.Key_Space)
      root.pressFilter();
    else
      return false;
    return true;
  }

  function moveSelection(delta) {
    if (root.page === "settings")
      return;
    if (root.page === "domain") {
      if (root.visibleRecords.length === 0)
        return;
      root.recordIndex = Math.max(0, Math.min(root.visibleRecords.length - 1, root.recordIndex + delta));
      recordList.positionViewAtIndex(root.recordIndex, ListView.Contain);
      return;
    }
    if (root.tab === "search") {
      if (root.filterOpen || root.arranged.length === 0)
        return;
      root.suggestIndex = Math.max(-1, Math.min(root.arranged.length - 1, root.suggestIndex + delta));
      if (root.suggestIndex >= 0)
        suggestList.positionViewAtIndex(root.suggestIndex, ListView.Contain);
      return;
    }
    if (root.visibleDomains.length === 0)
      return;
    root.selectedIndex = Math.max(0, Math.min(root.visibleDomains.length - 1, root.selectedIndex + delta));
    domainList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
  }

  function activate(withControl) {
    if (root.page === "settings")
      return;
    if (root.tab === "search") {
      if (root.filterOpen)
        root.closeFilter();
      else if (withControl && root.availability && root.availability.available)
        root.openUrl(Godaddy.searchUrl(root.availability.domain));
      else if (root.suggestIndex >= 0 && root.suggestIndex < root.arranged.length)
        root.pickSuggestion(root.arranged[root.suggestIndex].domain);
      else
        root.runSearch(root.searchText);
    } else if (root.page === "domain") {
      if (withControl)
        root.copy(root.domainName);
      else if (root.recordIndex >= 0 && root.recordIndex < root.visibleRecords.length)
        root.copy(root.visibleRecords[root.recordIndex].data);
    } else if (root.visibleDomains.length > 0 && (root.selectedIndex >= 0 || root.query.trim() !== "")) {
      // With nothing picked, Enter on a filter opens its first match.
      var name = root.visibleDomains[Math.max(0, root.selectedIndex)].domain;
      if (withControl)
        root.copy(name);
      else
        root.openDomain(name);
    }
  }

  // The value goes to wl-copy as its own argument after --, never through a
  // shell.
  function copy(value) {
    if (value === "")
      return;
    Quickshell.execDetached(["wl-copy", "--", value]);
    root.flash = strings.t("copied").arg(value);
    root.copiedValue = value;
    flashTimer.restart();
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

  // Keys shared by every page. The fields hand their keys here first;
  // anything not listed falls through to the field as typing.
  function handleKey(event, inField) {
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
    if (event.key === Qt.Key_Escape) {
      if (root.filterOpen)
        root.closeFilter();
      else if (root.page === "domain" && root.recordQuery !== "")
        root.clearRecordQuery();
      else if (root.page !== "list")
        root.goHome();
      else if (searchField.text !== "")
        root.clearField();
      else
        root.close();
      return true;
    }
    if (ctrl && event.key === Qt.Key_F) {
      root.toggleFilter();
      return true;
    }
    if (root.filterOpen && !ctrl && root.handleFilterKey(event))
      return true;
    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      root.switchPanel((event.modifiers & Qt.ShiftModifier) || event.key === Qt.Key_Backtab ? -1 : 1);
      return true;
    }
    if (ctrl && event.key === Qt.Key_1) {
      root.setTab("search");
      return true;
    }
    if (ctrl && event.key === Qt.Key_2) {
      root.setTab("mine");
      return true;
    }
    if (ctrl && event.key === Qt.Key_R) {
      root.refreshPage();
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
    if (!inField && root.page !== "list") {
      var back = root.rtl ? Qt.Key_Right : Qt.Key_Left;
      if (event.key === Qt.Key_Backspace || event.key === back) {
        root.goHome();
        return true;
      }
      // Typing on a domain's page filters its records.
      if (root.page === "domain" && recordField.visible && event.text !== "" && event.text.trim() !== "" && !ctrl) {
        recordField.forceActiveFocus();
        recordField.text = recordField.text + event.text;
        return true;
      }
    }
    return false;
  }

  onOpenedChanged: {
    if (!root.opened) {
      dnsRequest.cancel();
      availRequest.cancel();
      suggestRequest.cancel();
      return;
    }
    root.nowMs = Date.now();
    root.tab = "search";
    root.page = "list";
    root.flash = "";
    root.filterOpen = false;
    root.clearSearch();
    root.clearField();
    domainList.positionViewAtBeginning();
    // The list is fetched again when the panel opens on a stale or failed
    // one, so signing in or installing gddy shows up on the next open.
    if (root.loadedAt === 0 || root.domainsErrorCode !== "" || Date.now() - root.loadedAt > 10 * 60 * 1000)
      root.refreshDomains();
    root.focusPage();
    if (root.pendingAction) {
      var action = root.pendingAction;
      root.pendingAction = null;
      action();
    }
  }

  onVisibleDomainsChanged: if (root.selectedIndex >= root.visibleDomains.length)
    root.selectedIndex = root.visibleDomains.length - 1
  onVisibleRecordsChanged: if (root.recordIndex >= root.visibleRecords.length)
    root.recordIndex = root.visibleRecords.length - 1
  onArrangedChanged: if (root.suggestIndex >= root.arranged.length)
    root.suggestIndex = root.arranged.length - 1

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
        // A pick already showing its price keeps it steady as it is confirmed.
        root.priceSteady = root.confirming && result.available && root.pickedHint.price !== null;
        root.availability = result;
        verdictFade.restart();
        return;
      }
      root.availErrorCode = envelope.ok ? "UNREADABLE" : envelope.code;
      root.availErrorMessage = envelope.ok ? "" : envelope.message;
    }
  }

  GddyRequest {
    id: suggestRequest

    helper: root.helperPath
    onSettled: function (envelope) {
      root.suggestPending = false;
      if (envelope.ok) {
        root.suggestions = Godaddy.normalizeSuggestions(envelope.data);
        suggestFade.restart();
        return;
      }
      root.suggestErrorCode = envelope.code;
      root.suggestErrorMessage = envelope.message;
    }
  }

  GddyRequest {
    id: accountRequest

    helper: root.helperPath
    onSettled: function (envelope) {
      var a = envelope.ok && envelope.data && typeof envelope.data === "object" ? envelope.data : null;
      root.account = a ? {
        signedIn: a.signedIn === true,
        oauth: a.oauth === true,
        token: a.token === true,
        identity: typeof a.identity === "string" ? a.identity.slice(0, 254) : "",
        refreshable: a.refreshable === true,
        expiresAt: typeof a.expiresAt === "string" ? a.expiresAt.slice(0, 40) : ""
      } : null;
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

  Timer {
    id: flashTimer
    interval: 2200
    onTriggered: {
      root.flash = "";
      root.copiedValue = "";
    }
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
      root.whenOpen(function () {
        root.openDomain(domain);
      });
      return "ok";
    }
    //   omarchy-shell yamz8.godaddy check brand.com
    function check(domain: string): string {
      if (Godaddy.domainFromInput(domain) === "")
        return "not a domain";
      root.whenOpen(function () {
        root.setTab("search");
        searchField.text = String(domain).trim();
        root.runSearch(domain);
      });
      return "ok";
    }
    //   omarchy-shell yamz8.godaddy settings
    function settings(): void {
      root.whenOpen(function () {
        root.openSettings();
      });
    }
    //   omarchy-shell yamz8.godaddy search
    function search(): void {
      root.whenOpen(function () {
        root.setTab("search");
      });
    }
    //   omarchy-shell yamz8.godaddy filters
    function filters(): string {
      root.whenOpen(function () {
        root.setTab("search");
        root.filterOpen = true;
      });
      return "ok";
    }
  }

  BarIconButton {
    id: barButton

    anchors.fill: parent
    bar: root.bar
    active: root.summary.attention.length > 0
    labelText: root.barLabel()
    tooltipText: root.tooltip()
    iconComponent: Component {
      Item {
        GoDaddyMark {
          anchors.centerIn: parent
          size: Style.bar.iconCanvas
          color: barButton.active ? root.urgent : root.foreground
          opacity: root.blocked ? 0.45 : 1
        }
      }
    }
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
    focusTarget: root.page !== "list" || root.blocked ? pageKeys : searchField
    contentWidth: popout.fittedContentWidth(Style.space(380))
    contentHeight: popout.fittedContentHeight(content.implicitHeight, Style.space(560))

    // Holds keyboard focus where there is no field to type into.
    Item {
      id: pageKeys

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function (event) {
        if (root.handleKey(event, false))
          event.accepted = true;
      }
    }

    Column {
      id: content

      width: parent.width
      spacing: Style.space(12)

      // ── Header: the account, or settings ─────────────────────────────
      // The corner tiles are Omarchy's HeroButton, as on the Agents panel:
      // settings on the list; on settings, the settings tile turns into the
      // way back, the way the Agents + turns into a cross. The meta stays the
      // same on both, so the header does not jump.
      PanelHero {
        width: parent.width
        visible: root.page !== "domain"
        title: root.page === "settings" ? strings.t("settings.title") : strings.t("hero.title")
        meta: root.heroMeta()
        foreground: root.foreground
        fontFamily: root.fontFamily

        // The mark fills its box where a font glyph leaves room around it, and
        // its ink sits low in the box: drawn a little smaller and lifted, it
        // matches the built-in panels' hero glyphs against the title.
        iconComponent: Component {
          Item {
            implicitWidth: Style.font.display
            implicitHeight: Style.font.display

            GoDaddyMark {
              anchors.centerIn: parent
              anchors.verticalCenterOffset: -Style.space(2)
              size: Math.round(Style.font.display * 0.9)
              color: root.foreground
            }
          }
        }

        trailingControl: Component {
          Row {
            spacing: Style.space(6)

            HeroButton {
              visible: root.page === "settings"
              glyph: root.glyphOpen
              tooltip: strings.t("button.openGoDaddy")
              fontFamily: root.fontFamily
              onClicked: root.openUrl(Godaddy.PORTFOLIO_URL)
            }

            HeroButton {
              glyph: root.page === "settings" ? root.glyphClose : root.glyphSettings
              tooltip: root.page === "settings" ? strings.t("button.back") : strings.t("button.settings")
              fontFamily: root.fontFamily
              onClicked: root.page === "settings" ? root.goHome() : root.openSettings()
            }
          }
        }
      }

      Item {
        width: parent.width
        visible: root.page === "domain"
        implicitHeight: Math.max(backButton.height, pageTitle.implicitHeight + pageMeta.implicitHeight + Style.space(2))

        PanelActionButton {
          id: backButton

          anchors.left: parent.left
          anchors.leftMargin: -root.inkInset(backButton.width, backMetrics)
          anchors.verticalCenter: parent.verticalCenter
          iconText: root.glyphBack
          tooltipText: strings.t("button.back")
          foreground: root.foreground
          fontFamily: root.fontFamily
          fontSize: Style.font.heading
          onClicked: root.goHome()
        }

        Column {
          anchors.left: backButton.right
          anchors.right: pageAction.left
          anchors.leftMargin: Style.space(8)
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)

          Text {
            id: pageTitle

            width: parent.width
            text: root.domainName
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            font.bold: true
            elide: Text.ElideMiddle
          }

          Text {
            id: pageMeta

            width: parent.width
            text: root.flash !== "" ? root.flash : root.domainMeta()
            textFormat: Text.PlainText
            color: root.flash === "" && root.domainEntry && Godaddy.needsAttention(root.domainEntry, root.warnDays, root.alertAutoRenewing) ? root.urgent : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }

        HeroButton {
          id: pageAction

          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          glyph: root.glyphRefresh
          tooltip: strings.t("button.refresh")
          fontFamily: root.fontFamily
          opacity: dnsRequest.busy ? 0.45 : 1
          onClicked: if (!dnsRequest.busy)
            root.loadRecords()
        }
      }

      // The header rule every built-in panel draws under its hero.
      PanelSeparator {
        foreground: root.foreground
      }

      // ── Signed out, or no CLI ────────────────────────────────────────
      CursorSurface {
        width: parent.width
        visible: root.blocked && root.page === "list"
        bordered: true
        foreground: root.foreground
        implicitHeight: blockedColumn.implicitHeight + Style.space(28)

        Column {
          id: blockedColumn

          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.margins: Style.space(14)
          spacing: Style.space(10)

          Text {
            width: parent.width
            text: root.missingCli ? strings.t("error.noGddy.title") : strings.t("error.signedOut.title")
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.bold: true
            wrapMode: Text.WordWrap
          }

          Text {
            width: parent.width
            text: root.missingCli ? strings.t("error.noGddy") : strings.t("error.signedOut")
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Button {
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

      // ── Tabs, as the Basecamp plugin draws them ─────────────────────
      Item {
        width: parent.width
        visible: root.page === "list" && !root.blocked
        implicitHeight: tabRow.implicitHeight

        Row {
          id: tabRow

          anchors.left: parent.left
          spacing: Style.space(2)

          Button {
            text: strings.t("tab.search")
            selected: root.tab === "search"
            foreground: root.foreground
            background: "transparent"
            accent: root.accent
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            horizontalPadding: Style.space(7)
            verticalPadding: Style.space(1)
            onClicked: root.setTab("search")
          }

          Button {
            text: strings.t("tab.mine")
            selected: root.tab === "mine"
            foreground: root.foreground
            background: "transparent"
            accent: root.accent
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            horizontalPadding: Style.space(7)
            verticalPadding: Style.space(1)
            onClicked: root.setTab("mine")
          }
        }

        // Sync, small, on the count's baseline, its ink ending at the
        // content edge: the list refreshes by itself, so this is for after a
        // change made on GoDaddy.
        Text {
          id: syncGlyph

          anchors.right: parent.right
          anchors.rightMargin: -(syncMetrics.advanceWidth - syncMetrics.tightBoundingRect.x - syncMetrics.tightBoundingRect.width)
          anchors.baseline: countText.baseline
          visible: root.tab === "mine"
          text: root.glyphRefresh
          textFormat: Text.PlainText
          color: syncMouse.containsMouse ? root.foreground : root.dim
          opacity: domainsRequest.busy ? 0.45 : 1
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall

          MouseArea {
            id: syncMouse

            anchors.fill: parent
            anchors.margins: -Style.space(4)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: if (!domainsRequest.busy)
              root.refreshDomains()
          }

          PanelToolTip {
            visible: syncMouse.containsMouse
            text: strings.t("button.refresh")
          }
        }

        Text {
          id: countText

          anchors.right: syncGlyph.left
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: tabRow.verticalCenter
          visible: root.tab === "mine"
          text: root.countLabel()
          textFormat: Text.PlainText
          color: root.query.trim() === "" && root.summary.attention.length > 0 ? root.urgent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      // One field, whose job follows the tab: the domain to look up on
      // SEARCH, a filter on MY DOMAINS. On SEARCH a separate filter button
      // sits at its end, a square the height of the field, as on GoDaddy.
      Item {
        width: parent.width
        visible: root.page === "list" && !root.blocked
        implicitHeight: searchField.implicitHeight

        TextField {
          id: searchField

          anchors.left: parent.left
          anchors.right: filterButton.visible ? filterButton.left : parent.right
          anchors.rightMargin: filterButton.visible ? Style.space(6) : 0
          foreground: root.foreground
          placeholderText: root.tab === "search" ? strings.t("placeholder.search") : strings.t("placeholder.mine")
          onTextChanged: {
            if (root.tab === "search") {
              root.searchText = text;
              root.suggestIndex = -1;
              return;
            }
            root.query = text;
            root.selectedIndex = -1;
            domainList.positionViewAtBeginning();
          }
          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function (event) {
            if (root.handleKey(event, true))
              event.accepted = true;
          }
        }

        Button {
          id: filterButton

          visible: root.tab === "search"
          anchors.right: parent.right
          width: searchField.height
          height: searchField.height
          iconText: root.glyphFilter
          tooltipText: strings.t("button.filters")
          bordered: true
          selected: root.filterOpen
          foreground: root.filtersCustom ? root.accent : root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          horizontalPadding: 0
          verticalPadding: 0
          onClicked: root.toggleFilter()
        }
      }

      Text {
        width: parent.width
        visible: root.page === "list" && root.tab === "mine" && text !== ""
        text: !root.blocked && root.domainsErrorCode !== "" ? root.errorText(root.domainsErrorCode, root.domainsErrorMessage) : ""
        textFormat: Text.PlainText
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }

      // ── SEARCH: the filter, in place of the results while it is open ─
      Column {
        width: parent.width
        visible: root.page === "list" && root.tab === "search" && root.filterOpen && !root.blocked
        spacing: Style.space(10)

        PanelSectionHeader {
          text: strings.t("filter.sort")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Row {
          spacing: Style.space(2)

          Repeater {
            model: [
              {
                value: "recommended",
                label: strings.t("filter.recommended")
              },
              {
                value: "price",
                label: strings.t("filter.price")
              }
            ]

            delegate: Button {
              required property var modelData

              required property int index

              text: modelData.label
              selected: root.sortMode === modelData.value
              hasCursor: root.hasFilterCursor("sort", index)
              onHovered: function (isHovered) {
                if (isHovered)
                  root.setFilterCursor("sort", index);
              }
              foreground: root.foreground
              background: "transparent"
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(1)
              onClicked: root.sortMode = modelData.value
            }
          }
        }

        Item {
          width: parent.width
          implicitHeight: Math.max(endingsHeader.implicitHeight, clearButton.implicitHeight)

          PanelSectionHeader {
            id: endingsHeader

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("filter.endings")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Button {
            id: clearButton

            anchors.right: parent.right

            // Pulled out by its padding, so the label ends at the content edge.

            anchors.rightMargin: -Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            visible: root.tldFilter.length > 0
            text: strings.t("filter.clear")
            hasCursor: root.hasFilterCursor("clear", 0)
            onHovered: function (isHovered) {
              if (isHovered)
                root.setFilterCursor("clear", 0);
            }
            foreground: root.dim
            background: "transparent"
            accent: root.accent
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            horizontalPadding: Style.space(4)
            verticalPadding: Style.space(1)
            onClicked: root.clearTlds()
          }
        }

        Flow {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            id: endingChips

            model: Godaddy.TLD_CHOICES

            delegate: Button {
              required property string modelData
              required property int index

              text: "." + modelData
              hasCursor: root.hasFilterCursor("endings", index)
              onHovered: function (isHovered) {
                if (isHovered)
                  root.setFilterCursor("endings", index);
              }
              bordered: true
              selected: root.tldFilter.indexOf(modelData) >= 0
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(2)
              onClicked: root.toggleTld(modelData)
            }
          }
        }

        Text {
          width: parent.width
          visible: root.tldFilter.length === 0
          text: strings.t("filter.any")
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        Item {
          width: parent.width
          implicitHeight: Math.max(similarLabel.implicitHeight, similarSwitch.implicitHeight)

          Column {
            id: similarLabel

            anchors.left: parent.left
            anchors.right: similarSwitch.left
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(1)

            Text {
              width: parent.width
              text: strings.t("filter.similar")
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              width: parent.width
              text: strings.t("filter.similarHint")
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          ToggleSwitch {
            id: similarSwitch

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            checked: root.similarNames
            foreground: root.foreground
            hasCursor: root.hasFilterCursor("similar", 0)
            onHovered: function (isHovered) {
              if (isHovered)
                root.setFilterCursor("similar", 0);
            }
            onToggled: root.similarNames = !root.similarNames
          }
        }

        Button {
          width: parent.width
          text: strings.t("filter.done")
          bordered: true
          selected: true
          hasCursor: root.hasFilterCursor("done", 0)
          onHovered: function (isHovered) {
            if (isHovered)
              root.setFilterCursor("done", 0);
          }
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          onClicked: root.closeFilter()
        }
      }

      // ── SEARCH: the domain asked about ───────────────────────────────
      Text {
        width: parent.width
        visible: root.page === "list" && root.tab === "search" && !root.filterOpen && !root.blocked && root.availability === null && !root.checking
        topPadding: Style.space(12)
        bottomPadding: Style.space(12)
        text: availRequest.busy ? strings.t("state.checking") : root.availErrorCode !== "" ? root.errorText(root.availErrorCode, root.availErrorMessage) : strings.t("search.hint")
        textFormat: Text.PlainText
        color: root.availErrorCode !== "" && !availRequest.busy ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
      }

      CursorSurface {
        width: parent.width
        visible: root.page === "list" && root.tab === "search" && !root.filterOpen && (root.availability !== null || root.checking)
        current: root.availability !== null && root.availability.available
        bordered: true
        foreground: root.foreground
        implicitHeight: verdictRow.implicitHeight + Style.space(24)

        RowLayout {
          id: verdictRow

          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(14)
          anchors.rightMargin: Style.space(14)
          spacing: Style.space(12)

          // The verdict's icon, or a spinner in its place while checking.
          Item {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: verdictGlyph.implicitWidth
            implicitHeight: verdictGlyph.implicitHeight

            Text {
              id: verdictGlyph

              anchors.centerIn: parent
              opacity: root.checking ? 0 : root.verdictReveal
              // Your own domain is taken, but by you: a check, not a cross.
              text: root.availability && (root.availability.available || root.checkedOwned) ? root.glyphAvailable : root.glyphTaken
              textFormat: Text.PlainText
              color: root.availability && root.availability.available ? root.accent : root.checkedOwned ? root.foreground : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }

            Text {
              anchors.centerIn: parent
              visible: root.checking
              text: root.glyphChecking
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.title

              RotationAnimator on rotation {
                running: root.opened && root.checking && !Style.reduceMotion
                from: 0
                to: 360
                duration: Style.duration(900)
                loops: Animation.Infinite
              }
            }
          }

          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(2)

            Text {
              Layout.fillWidth: true
              // The name shows at once: it is known before GoDaddy answers.
              text: root.availability ? root.availability.domain : root.checkedDomain
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideMiddle
            }

            Text {
              Layout.fillWidth: true
              text: root.confirming ? strings.t("state.confirming") : root.checking ? strings.t("state.checking") : root.availability === null ? "" : root.availability.available ? strings.t("available.yes") : root.checkedOwned ? strings.t("available.yours") : strings.t("available.no")
              textFormat: Text.PlainText
              opacity: root.checking ? 1 : root.verdictReveal
              color: root.availability && root.availability.available ? root.accent : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            Text {
              Layout.fillWidth: true
              visible: root.availability !== null && !root.availability.definitive
              text: strings.t("available.estimate")
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          // A picked suggestion's price while the check confirms it.
          ColumnLayout {
            visible: root.confirming
            spacing: Style.space(2)
            Layout.alignment: Qt.AlignVCenter

            Text {
              Layout.alignment: Qt.AlignRight
              text: root.pickedHint === null ? "" : root.pickedHint.price !== null ? root.money(root.pickedHint.price, root.pickedHint.currency) : strings.t("suggest.noPrice")
              textFormat: Text.PlainText
              color: root.pickedHint !== null && root.pickedHint.price !== null ? root.foreground : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: root.pickedHint !== null && root.pickedHint.price !== null
            }

            Text {
              Layout.alignment: Qt.AlignRight
              visible: root.pickedHint !== null && root.pickedHint.renewal !== null
              text: root.pickedHint !== null && root.pickedHint.renewal !== null ? strings.t("available.renews").arg(Commons.I18n.formatNumber(root.pickedHint.renewal, 2)) : ""
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // Placeholders for the price and renewal while checking.
          ColumnLayout {
            visible: root.checking && !root.confirming
            spacing: Style.space(6)
            Layout.alignment: Qt.AlignVCenter

            Rectangle {
              Layout.alignment: Qt.AlignRight
              implicitWidth: Style.space(64)
              implicitHeight: Math.round(Style.font.body * 0.7)
              radius: height / 2
              color: root.foreground
              opacity: root.skeletonOpacity
            }

            Rectangle {
              Layout.alignment: Qt.AlignRight
              implicitWidth: Style.space(46)
              implicitHeight: Math.round(Style.font.caption * 0.7)
              radius: height / 2
              color: root.foreground
              opacity: root.skeletonOpacity
            }
          }

          // First-year price, and what it renews at.
          ColumnLayout {
            visible: root.availability !== null && root.availability.available && root.checkedTerm !== null
            opacity: root.priceSteady ? 1 : root.verdictReveal
            spacing: Style.space(2)
            Layout.alignment: Qt.AlignVCenter

            Text {
              Layout.alignment: Qt.AlignRight
              text: root.checkedTerm ? root.money(root.checkedTerm.price, root.availability.currency) : ""
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: true
            }

            Text {
              Layout.alignment: Qt.AlignRight
              visible: root.checkedTerm !== null && root.checkedTerm.renewal !== null
              text: root.checkedTerm && root.checkedTerm.renewal !== null ? strings.t("available.renews").arg(Commons.I18n.formatNumber(root.checkedTerm.renewal, 2)) : ""
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }

        // An owned domain opens to its own page from here.
        MouseArea {
          anchors.fill: parent
          enabled: root.checkedOwned
          cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: root.openDomain(root.checkedDomain)
        }
      }

      Button {
        width: parent.width
        visible: root.page === "list" && root.tab === "search" && !root.filterOpen && root.availability !== null && root.availability.available
        text: strings.t("available.register")
        bordered: true
        selected: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        onClicked: root.openUrl(Godaddy.searchUrl(root.availability.domain))
      }

      // ── SEARCH: other endings for the name ──────────────────────────
      Item {
        width: parent.width
        visible: root.page === "list" && root.tab === "search" && !root.filterOpen && root.seed !== ""
        implicitHeight: moreHeader.implicitHeight

        PanelSectionHeader {
          id: moreHeader

          anchors.left: parent.left
          text: root.similarNames ? strings.t("section.moreOptions") : strings.t("section.moreEndings")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Text {
          anchors.right: parent.right
          anchors.verticalCenter: moreHeader.verticalCenter
          visible: root.arranged.length > 0
          text: Commons.I18n.formatNumber(root.arranged.length)
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      ListView {
        id: suggestList

        width: parent.width
        height: visible ? Math.min(contentHeight, Style.space(216)) : 0
        visible: root.page === "list" && root.tab === "search" && !root.filterOpen && root.arranged.length > 0
        clip: true
        spacing: Style.space(2)
        model: root.arranged
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar {
          policy: ScrollBar.AsNeeded
        }

        NumberAnimation {
          id: suggestFade

          target: suggestList
          property: "opacity"
          from: 0
          to: 1
          duration: Style.duration(180)
          easing.type: Easing.OutCubic
        }

        delegate: CursorSurface {
          id: suggestRow

          required property var modelData
          required property int index

          width: ListView.view.width
          implicitHeight: suggestBody.implicitHeight + Style.space(12)
          hasCursor: index === root.suggestIndex
          foreground: root.foreground

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.suggestIndex = suggestRow.index
            onExited: if (root.suggestIndex === suggestRow.index)
              root.suggestIndex = -1
            onClicked: root.pickSuggestion(suggestRow.modelData.domain)
          }

          RowLayout {
            id: suggestBody

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            spacing: Style.space(10)

            Text {
              Layout.fillWidth: true
              text: suggestRow.modelData.domain
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
            }

            ColumnLayout {
              spacing: Style.space(1)
              Layout.alignment: Qt.AlignVCenter

              Text {
                Layout.alignment: Qt.AlignRight
                text: suggestRow.modelData.price !== null ? root.money(suggestRow.modelData.price, suggestRow.modelData.currency) : strings.t("suggest.noPrice")
                textFormat: Text.PlainText
                color: suggestRow.modelData.price !== null ? root.foreground : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                Layout.alignment: Qt.AlignRight
                visible: suggestRow.modelData.renewal !== null
                text: suggestRow.modelData.renewal !== null ? strings.t("available.renews").arg(Commons.I18n.formatNumber(suggestRow.modelData.renewal, 2)) : ""
                textFormat: Text.PlainText
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }
        }
      }

      // Placeholder rows while the other endings load, built from the same
      // text sizes as the real rows and cut at the list's height, so the list
      // lands where they were.
      Column {
        width: parent.width
        height: visible ? Math.min(implicitHeight, Style.space(216)) : 0
        visible: root.page === "list" && root.tab === "search" && !root.filterOpen && root.suggestLoading
        clip: true
        spacing: Style.space(2)

        Repeater {
          model: 6

          delegate: Item {
            id: skeletonRow

            required property int index

            width: parent.width
            implicitHeight: skeletonBody.implicitHeight + Style.space(12)

            RowLayout {
              id: skeletonBody

              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(10)

              Item {
                Layout.fillWidth: true
                implicitHeight: nameSize.implicitHeight

                Text {
                  id: nameSize

                  text: " "
                  textFormat: Text.PlainText
                  color: "transparent"
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                }

                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width * [0.46, 0.36, 0.52, 0.32, 0.42, 0.38][skeletonRow.index]
                  height: Math.round(nameSize.implicitHeight * 0.5)
                  radius: height / 2
                  color: root.foreground
                  opacity: root.skeletonOpacity
                }
              }

              ColumnLayout {
                spacing: Style.space(1)
                Layout.alignment: Qt.AlignVCenter

                Item {
                  Layout.alignment: Qt.AlignRight
                  implicitWidth: Style.space(58)
                  implicitHeight: priceSize.implicitHeight

                  Text {
                    id: priceSize

                    text: " "
                    textFormat: Text.PlainText
                    color: "transparent"
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }

                  Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: Math.round(priceSize.implicitHeight * 0.5)
                    radius: height / 2
                    color: root.foreground
                    opacity: root.skeletonOpacity
                  }
                }

                Item {
                  Layout.alignment: Qt.AlignRight
                  implicitWidth: Style.space(44)
                  implicitHeight: renewSize.implicitHeight

                  Text {
                    id: renewSize

                    text: " "
                    textFormat: Text.PlainText
                    color: "transparent"
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: Math.round(renewSize.implicitHeight * 0.5)
                    radius: height / 2
                    color: root.foreground
                    opacity: root.skeletonOpacity * 0.7
                  }
                }
              }
            }
          }
        }
      }

      Text {
        width: parent.width
        visible: root.page === "list" && root.tab === "search" && !root.filterOpen && root.seed !== "" && root.arranged.length === 0 && !root.suggestLoading
        topPadding: Style.space(4)
        bottomPadding: Style.space(4)
        text: root.suggestErrorCode !== "" ? root.errorText(root.suggestErrorCode, root.suggestErrorMessage) : strings.t("suggest.none")
        textFormat: Text.PlainText
        color: root.suggestErrorCode !== "" ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
      }

      Text {
        width: parent.width
        visible: root.page === "list" && root.tab === "search" && !root.filterOpen && (root.arranged.length > 0 || root.suggestLoading || (root.availability !== null && root.availability.available))
        text: strings.t("available.fees")
        textFormat: Text.PlainText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      // ── MY DOMAINS ───────────────────────────────────────────────────
      ListView {
        id: domainList

        width: parent.width
        height: visible ? Math.min(contentHeight, Style.space(372)) : 0
        visible: root.page === "list" && root.tab === "mine" && root.visibleDomains.length > 0
        clip: true
        spacing: Style.space(2)
        model: root.visibleDomains
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar {
          policy: ScrollBar.AsNeeded
        }

        delegate: CursorSurface {
          id: row

          required property var modelData
          required property int index
          readonly property bool attention: Godaddy.needsAttention(modelData, root.warnDays, root.alertAutoRenewing)

          width: ListView.view.width
          implicitHeight: rowBody.implicitHeight + Style.space(14)
          hasCursor: index === root.selectedIndex
          foreground: root.foreground

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onEntered: root.selectedIndex = row.index
            onExited: if (root.selectedIndex === row.index)
              root.selectedIndex = -1
            onClicked: function (mouse) {
              root.selectedIndex = row.index;
              if (mouse.button === Qt.RightButton)
                root.copy(row.modelData.domain);
              else
                root.openDomain(row.modelData.domain);
            }
          }

          RowLayout {
            id: rowBody

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            spacing: Style.space(10)

            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(1)

              Text {
                Layout.fillWidth: true
                text: row.modelData.domain
                textFormat: Text.PlainText
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                elide: Text.ElideRight
              }

              Text {
                Layout.fillWidth: true
                text: root.rowDetail(row.modelData)
                textFormat: Text.PlainText
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            // Copy the name without opening the domain. Dim at rest, full on
            // the row under the cursor.
            Button {
              id: copyButton

              Layout.alignment: Qt.AlignVCenter
              readonly property bool copied: root.copiedValue === row.modelData.domain

              opacity: copied || row.hasCursor || copyButton.hot ? 1 : 0.55
              iconText: copied ? root.glyphCopied : root.glyphCopy
              iconSize: Style.font.body
              tooltipText: strings.t("button.copyDomain")
              foreground: copied ? root.accent : root.dim
              accent: root.accent
              fontFamily: root.fontFamily
              horizontalPadding: Style.space(4)
              verticalPadding: Style.space(2)
              onHovered: function (isHovered) {
                if (isHovered)
                  root.selectedIndex = row.index;
              }
              onClicked: root.copy(row.modelData.domain)
            }

            Text {
              text: root.daysShort(row.modelData.daysLeft)
              textFormat: Text.PlainText
              color: row.attention ? root.urgent : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: row.attention
              horizontalAlignment: Text.AlignRight
              // As wide as "999d", so the copy buttons line up down the list.
              Layout.minimumWidth: daysWidth.width
              Layout.alignment: Qt.AlignVCenter

              TextMetrics {
                id: daysWidth

                text: "999d"
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
          }
        }
      }

      Text {
        width: parent.width
        visible: root.page === "list" && root.tab === "mine" && !root.blocked && root.visibleDomains.length === 0
        topPadding: Style.space(12)
        bottomPadding: Style.space(12)
        text: domainsRequest.busy && root.domains.length === 0 ? strings.t("state.loading") : root.domains.length === 0 ? (root.domainsErrorCode !== "" ? "" : strings.t("state.noDomains")) : strings.t("state.noMatch")
        textFormat: Text.PlainText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
      }

      // ── Settings: who is signed in, and the two settings that matter ─
      Column {
        width: parent.width
        visible: root.page === "settings"
        spacing: Style.space(10)

        Repeater {
          model: root.page !== "settings" ? [] : [
            {
              label: root.account && root.account.signedIn ? strings.t("account.identity") : strings.t("account.status"),
              value: root.account === null ? (accountRequest.busy ? strings.t("state.loading") : root.missingCli ? strings.t("hero.noGddy") : strings.t("account.unknown")) : !root.account.signedIn ? strings.t("hero.signedOut") : root.account.identity !== "" ? root.account.identity : root.account.token ? strings.t("account.tokenOnly") : strings.t("account.unknown")
            },
            {
              label: strings.t("settings.background"),
              value: root.refreshHours > 0 ? strings.tn("settings.everyHours", root.refreshHours).arg(Commons.I18n.formatNumber(root.refreshHours)) : strings.t("settings.off")
            },
            {
              label: strings.t("settings.warn"),
              value: root.warnLabel()
            }
          ]

          delegate: Item {
            required property var modelData

            width: parent.width
            implicitHeight: settingLabel.implicitHeight

            Text {
              id: settingLabel

              anchors.left: parent.left
              text: modelData.label
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, parent.width - settingLabel.implicitWidth - Style.space(16))
              text: modelData.value
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              horizontalAlignment: Text.AlignRight
              elide: Text.ElideMiddle
            }
          }
        }
      }

      // ── A domain: the facts, then its DNS records ────────────────────
      Column {
        width: parent.width
        visible: root.page === "domain" && root.domainEntry !== null
        spacing: Style.space(6)

        Repeater {
          model: root.domainEntry ? [
            {
              label: strings.t("fact.renewal"),
              value: root.domainEntry.autoRenew ? strings.t("fact.autoRenew") : strings.t("fact.manual")
            },
            {
              label: strings.t("fact.dns"),
              value: root.domainEntry.goDaddyDns ? strings.t("fact.dnsGoDaddy") : (root.domainEntry.nameServers.length > 0 ? root.domainEntry.nameServers[0] : strings.t("fact.dnsElsewhere"))
            },
            {
              label: strings.t("fact.status"),
              value: root.statusLabel(root.domainEntry.status)
            }
          ] : []

          delegate: Item {
            required property var modelData

            width: parent.width
            implicitHeight: Math.max(factLabel.implicitHeight, factValue.implicitHeight)

            Text {
              id: factLabel

              anchors.left: parent.left
              text: modelData.label
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              id: factValue

              anchors.right: parent.right
              width: Math.min(implicitWidth, parent.width - factLabel.implicitWidth - Style.space(16))
              text: modelData.value
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              horizontalAlignment: Text.AlignRight
              elide: Text.ElideLeft
            }
          }
        }
      }

      PanelSeparator {
        visible: root.page === "domain"
        foreground: root.foreground
      }

      Item {
        width: parent.width
        visible: root.page === "domain"
        implicitHeight: recordsHeader.implicitHeight

        PanelSectionHeader {
          id: recordsHeader

          anchors.left: parent.left
          text: strings.t("section.records")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Text {
          anchors.right: parent.right
          anchors.verticalCenter: recordsHeader.verticalCenter
          visible: root.records.length > 0
          text: root.recordQuery.trim() !== "" ? strings.t("count.shown").arg(Commons.I18n.formatNumber(root.visibleRecords.length)).arg(Commons.I18n.formatNumber(root.records.length)) : Commons.I18n.formatNumber(root.records.length)
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      // A domain pointed at other nameservers may still have a zone at
      // GoDaddy, but it is not the one anybody resolves from.
      Text {
        width: parent.width
        visible: root.page === "domain" && root.dnsElsewhere && root.dnsErrorCode !== "ZONE_NOT_FOUND"
        text: strings.t("dns.elsewhere")
        textFormat: Text.PlainText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      TextField {
        id: recordField

        width: parent.width
        visible: root.page === "domain" && root.records.length > 8
        foreground: root.foreground
        placeholderText: strings.t("placeholder.records")
        onTextChanged: {
          root.recordQuery = text;
          root.recordIndex = -1;
          recordList.positionViewAtBeginning();
        }
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function (event) {
          if (root.handleKey(event, true))
            event.accepted = true;
        }
      }

      ListView {
        id: recordList

        width: parent.width
        height: visible ? Math.min(contentHeight, Style.space(300)) : 0
        visible: root.page === "domain" && root.visibleRecords.length > 0
        clip: true
        spacing: Style.space(2)
        model: root.visibleRecords
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar {
          policy: ScrollBar.AsNeeded
        }

        delegate: CursorSurface {
          id: recordRow

          required property var modelData
          required property int index

          width: ListView.view.width
          implicitHeight: recordBody.implicitHeight + Style.space(12)
          hasCursor: index === root.recordIndex
          foreground: root.foreground

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.recordIndex = recordRow.index
            onExited: if (root.recordIndex === recordRow.index)
              root.recordIndex = -1
            onClicked: {
              root.recordIndex = recordRow.index;
              root.copy(recordRow.modelData.data);
            }
          }

          RowLayout {
            id: recordBody

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            spacing: Style.space(10)

            Text {
              text: recordRow.modelData.type
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              Layout.preferredWidth: Style.space(40)
              Layout.alignment: Qt.AlignTop
              topPadding: Style.space(1)
            }

            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(1)

              Text {
                Layout.fillWidth: true
                text: recordRow.modelData.name
                textFormat: Text.PlainText
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }

              Text {
                Layout.fillWidth: true
                // An SOA or a bare record has no value worth a second line.
                visible: text !== ""
                text: (recordRow.modelData.priority !== null ? Commons.I18n.formatNumber(recordRow.modelData.priority) + "  " : "") + recordRow.modelData.data
                textFormat: Text.PlainText
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }
          }
        }
      }

      Text {
        width: parent.width
        visible: root.page === "domain" && root.visibleRecords.length === 0
        topPadding: Style.space(8)
        bottomPadding: Style.space(8)
        text: dnsRequest.busy ? strings.t("state.loading") : root.zoneElsewhere ? strings.t("dns.hostedElsewhere") : root.dnsErrorCode !== "" ? root.errorText(root.dnsErrorCode, root.dnsErrorMessage) : root.records.length === 0 ? strings.t("dns.empty") : strings.t("dns.noMatch")
        textFormat: Text.PlainText
        color: root.dnsErrorCode !== "" && !root.zoneElsewhere && !dnsRequest.busy ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
      }
    }
  }
}

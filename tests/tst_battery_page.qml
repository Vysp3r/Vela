import QtQuick
import QtTest
import "../launcher"
import ".."

TestCase {
    name: "BatteryPage"
    width: 600
    height: 1100
    visible: true
    when: windowShown
    Theme { id: theme }
    QtObject {
        id: service
        property var batteryDevices: []
        property var upsDevices: []
        property bool onBattery: false
        property bool busy: false
        property string actionFeedbackKey: ""
        property string actionErrorText: ""
        property string actionBusyText: "Applying…"
        property var capabilities: ({profiles: ["balanced", "power-saver"], activeProfile: "balanced", profileDetail: "", batteries: [{path: "BAT0", name: "Battery", supported: true, enabled: false, start: 50, end: 80}], chargeDetail: ""})
        property string chosenProfile: ""
        property bool chargeEnabled: false
        property int refreshes: 0
        function refresh() { refreshes++; }
        function percent(device) { return device.percentage ?? -1; }
        function deviceStatus(device) { return "Discharging · 2 h remaining"; }
        function setProfile(value) {
            chosenProfile = value;
            actionErrorText = "";
            busy = true;
        }
        function setChargeLimit(path, value) { chargeEnabled = value; }
    }
    BatteryPage { id: page; width: 560; theme: theme; service: service }
    function test_controls() {
        const profile = findChild(page, "powerProfile");
        verify(profile.visible);
        compare(profile.count, 2);
        compare(profile.currentText, "Balanced");
        compare(profile.textAt(1), "Power Saver");
        profile.forceActiveFocus();
        keyClick(Qt.Key_Down);
        compare(service.chosenProfile, "power-saver");
        compare(service.actionFeedbackKey, "profile");
        verify(!profile.enabled);
        compare(profile.currentText, "Balanced");
        service.busy = false;
        service.actionErrorText = "Authorization denied";
        compare(findChild(page, "powerProfileError").text, "Authorization denied");
        compare(profile.currentText, "Balanced");

        profile.forceActiveFocus();
        keyClick(Qt.Key_Down);
        service.capabilities = Object.assign({}, service.capabilities, {activeProfile: "power-saver"});
        service.busy = false;
        compare(profile.currentText, "Power Saver");
        verify(!findChild(page, "powerProfileError").visible);
        const charge = findChild(page, "chargeLimit_BAT0");
        charge.trigger();
        verify(service.chargeEnabled);
        service.busy = true;
        verify(!profile.enabled);
        verify(!charge.enabled);
        service.busy = false;
    }
    function test_hardware_visibility() {
        const readings = findChild(page, "batteryReadings");
        const limits = findChild(page, "batteryChargeLimits");
        const upsReadings = findChild(page, "upsReadings");
        const profiles = findChild(page, "powerProfiles");
        verify(readings.visible);
        verify(limits.visible);
        verify(findChild(readings, "batteryChargeLimits") === limits);
        verify(!upsReadings.visible);
        service.capabilities = Object.assign({}, service.capabilities, {batteries: []});
        verify(!readings.visible);
        service.batteryDevices = [{model: "System battery", healthSupported: true, healthPercentage: 0.91, percentage: 50}];
        verify(readings.visible);
        compare(findChild(readings, "powerChargeLevel").value, 50);
        verify(!limits.visible);
        service.batteryDevices = [];
        verify(!readings.visible);
        service.upsDevices = [{model: "Desktop UPS", percentage: 92}];
        verify(upsReadings.visible);
        verify(!readings.visible);
        compare(findChild(upsReadings, "powerChargeLevel").value, 92);
        service.batteryDevices = [{model: "System battery", percentage: 50}];
        tryVerify(() => profiles.y + profiles.height <= readings.y && readings.y + readings.height <= upsReadings.y);
        service.batteryDevices = [];
        service.upsDevices = [{model: "Desktop UPS"}];
        verify(!findChild(upsReadings, "powerChargeLevel").visible);
        service.upsDevices = [];
    }
    function test_refresh_on_open() {
        compare(service.refreshes, 1);
        const status = findChild(page, "powerControlsStatus");
        page.visible = false;
        page.visible = true;
        tryCompare(service, "refreshes", 2);
        compare(service.actionFeedbackKey, "refresh");
        service.busy = true;
        compare(status.text, "Checking power controls…");
        service.busy = false;
        service.actionErrorText = "Power service unavailable.";
        compare(status.text, service.actionErrorText);
        service.actionErrorText = "";
        verify(!status.visible);

        service.actionFeedbackKey = "profile";
        service.busy = true;
        page.visible = false;
        page.visible = true;
        wait(0);
        compare(service.refreshes, 2);
        compare(service.actionFeedbackKey, "profile");
        service.busy = false;
    }
    function test_unavailable() {
        service.capabilities = {profiles: [], activeProfile: "", profileDetail: "Unavailable", batteries: [], chargeDetail: "No battery"};
        wait(1);
        verify(page.implicitHeight > 0);
        verify(!findChild(page, "batteryReadings").visible);
        verify(!findChild(page, "batteryChargeLimits").visible);
        verify(!findChild(page, "powerRefresh"));
        verify(!findChild(page, "powerProfile").visible);
        verify(findChild(page, "powerProfileUnavailable").visible);
    }
}

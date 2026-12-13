//@ pragma UseQApplication
import QtQuick
import Quickshell
import QtTest
import "launcher"
import "."
ShellRoot {
    id: root
    property int step: 0
    Theme { id: theme; uiScale: root.step === 1 ? 1.25 : 1; lightTheme: root.step === 1 }
    State { id: state; launcherOpen: true }
    QtObject {
        id: featureMock
        property QtObject setup: QtObject {
            property var rows: [{key:"night",name:"Night Light",explanation:"Warmer colors",status:"Missing software",decision:"skipped",detail:"Hardware and software unavailable"}, {key:"brightness",name:"Brightness",explanation:"Hardware controls",status:"No hardware detected",decision:"pending",detail:"Enable DDC/CI in the monitor menu."}]
            property var preview: null
            property var recovery: []
            property bool busy: false
            property string error: ""
            property string message: ""
            signal finishedAction(string action)
            signal openRequested(string key)
            signal firstRunRequested()
            function open(key) { openRequested(key || ""); }
            property var lastRequest: ({})
            property int applyCount: 0
            property int refreshCount: 0
            property bool noChanges: false
            function refresh() { refreshCount++; preview = null; error = ""; finishedAction("status"); }
            function run(request) {
                lastRequest = request;
                if (request.action === "apply") applyCount++;
                error = "";
                if (["apply", "skip"].includes(request.action)) {
                    const key = request.key || preview.key;
                    rows = rows.map(r => r.key === key ? Object.assign({}, r, {decision: request.action === "skip" ? "skipped" : noChanges ? "reviewed" : "applied"}) : r);
                    preview = null;
                }
                if (request.action === "preview") preview = {
                    key:request.key,token:"fixture",seal:"fixture",actionable:!noChanges,
                    fileChanges:noChanges ? [] : [{path:"/temporary/config/display.conf",action:"Update",kind:"file"}],
                    consequence:"A selected file would change. Review before applying.",
                    diff:"--- /temporary/config/current\n+++ /temporary/config/proposed\n+ Vela-owned include\n" + "Long configuration explanation. ".repeat(40),
                    commands:noChanges ? [] : [["systemctl", "--user", "daemon-reload"]]
                };
                finishedAction(request.action);
            }
        }

        property string capabilityStatus: "Available"
        function entry(key) { return {status: capabilityStatus, detail: "Technical diagnostics"}; }
        function refresh() {}
    }
    SetupWindow {
        id: setupWindow; theme: theme; integrations: featureMock; appState: state
        TestCase { id: setupKeys; name: "SetupInput"; when: false }
    }
    CapabilityNotice {
        id: notice
        theme: theme; integrations: featureMock; appState: state; capability: "network"
    }
    function findItem(item, name) {
        if (item.objectName === name) return item;
        for (const child of item.children || []) { const found = findItem(child, name); if(found) return found; }
        return null;
    }
    Timer {
        interval: 250; running: true; repeat: false
        onTriggered: {
            try {
                for (const status of ["Available", "Idle", "Intentionally disabled", "No hardware detected", "Not checked"]) {
                    featureMock.capabilityStatus = status;
                    if (notice.needsAttention) throw Error("Unnecessary setup notice: " + status);
                }
                for (const status of ["Missing software", "Needs configuration"]) {
                    featureMock.capabilityStatus = status;
                    if (!notice.needsAttention) throw Error("Missing setup notice: " + status);
                }
                for(root.step = 0; root.step < 2; root.step++) {
                    const initialApplies=featureMock.setup.applyCount;
                    const initialChecks=featureMock.setup.refreshCount;
                    state.launcherOpen = true;
                    featureMock.setup.firstRunRequested(); setupKeys.wait(50);
                    root.findItem(setupWindow.contentItem,"setupWizard").grabToImage(result=>result.saveToFile(Quickshell.shellPath("ui-setup-welcome-"+root.step+".png")));setupKeys.wait(60);
                            if (!setupWindow.visible || state.launcherOpen) throw Error("Setup must open independently of launcher");
                            const primary=root.findItem(setupWindow.contentItem,"setupPrimary");
                            if(!primary.enabled || primary.label!=="Start setup")throw Error("Wizard must start with welcome");
                            if(featureMock.setup.refreshCount!==initialChecks)throw Error("Welcome started setup checks without consent");
                            const wizard=root.findItem(setupWindow.contentItem,"setupWizard");
                            primary.trigger();setupKeys.wait(10);
                            if(!primary.enabled || primary.label!=="Continue")throw Error("Missing software must allow continuing");
                            if(root.findItem(setupWindow.contentItem,"setupSkip").visible)throw Error("Redundant skip for unavailable feature");
                            primary.trigger();setupKeys.wait(10);
                            if(featureMock.setup.lastRequest.action!=="preview" || primary.label!=="Apply and continue")throw Error("Step was not checked automatically");
                            const count=featureMock.setup.applyCount;
                            if(count!==initialApplies)throw Error("Automatic checks applied changes without consent");
                            if(root.findItem(setupWindow.contentItem,"setupDiff").visible)throw Error("Technical diff shown by default");
                            if(!root.findItem(setupWindow.contentItem,"setupFileChanges").visible)throw Error("File changes hidden before consent");
                            const disclosure = root.findItem(setupWindow.contentItem, "setupDetails");
                            disclosure.forceActiveFocus();
                            setupKeys.keyClick(Qt.Key_Return); setupKeys.wait(10);
                            const diff = root.findItem(setupWindow.contentItem,"setupDiff");
                            const commands = root.findItem(setupWindow.contentItem,"setupCommands");
                            if (!disclosure.expanded || !diff.visible || !commands.visible)
                                throw Error("Technical details inaccessible by keyboard");
                            const diffText = root.findItem(diff, "setupCodeText");
                            if (!diffText.readOnly || !diffText.selectByMouse || diffText.font.family !== "monospace")
                                throw Error("Technical diff must be selectable monospace text");
                            if (!root.findItem(commands, "setupCodeText").text.includes("systemctl --user daemon-reload"))
                                throw Error("Proposed command is missing");
                            wizard.grabToImage(result=>result.saveToFile(Quickshell.shellPath("ui-setup-details-"+root.step+".png"))); setupKeys.wait(60);
                            root.findItem(setupWindow.contentItem,"setupDetails").activated();
                            primary.forceActiveFocus();
                            const pos=primary.mapToItem(setupWindow.contentItem,0,0);
                            if(pos.y+primary.height>setupWindow.contentItem.height)throw Error("Wizard footer outside window");
                            wizard.grabToImage(result=>result.saveToFile(Quickshell.shellPath("ui-setup-review-"+root.step+".png")));setupKeys.wait(60);
                            featureMock.setup.busy=true;setupKeys.wait(10);
                            if(primary.enabled)throw Error("Apply enabled during pending work");
                            featureMock.setup.busy=false;
                            featureMock.setup.error="A file changed since preview.";
                            if(primary.label!=="Check again")throw Error("Error should offer a fresh check");
                            primary.trigger();setupKeys.wait(10);
                            if(primary.label!=="Apply and continue" || featureMock.setup.applyCount!==count)throw Error("Retry applied stale preview");
                            primary.trigger();setupKeys.wait(10);
                            if(primary.label!=="Finish setup")throw Error("Apply did not advance to summary");
                            if (!root.findItem(wizard, "setupSummary-applied") || !root.findItem(wizard, "setupSummary-later") ||
                                    root.findItem(wizard, "setupSummary-reviewed"))
                                throw Error("Summary must group changes and skipped features without empty groups");
                            wizard.grabToImage(result=>result.saveToFile(Quickshell.shellPath("ui-setup-summary-"+root.step+".png")));setupKeys.wait(60);
                            primary.trigger();setupKeys.wait(10);
                            if(setupWindow.visible || !state.launcherOpen || featureMock.setup.lastRequest.action!=="finish")throw Error("Finish did not open the launcher");
                            featureMock.setup.open("night");setupKeys.wait(10);
                            if(!setupWindow.visible || primary.label!=="Continue")throw Error("Contextual feature setup failed");
                            root.findItem(setupWindow.contentItem,"setupBack").trigger();setupKeys.wait(10);
                            root.findItem(setupWindow.contentItem,"setupBack").trigger();setupKeys.wait(10);
                            if(setupWindow.visible || !state.launcherOpen)throw Error("Open launcher did not leave setup");
                            const savedRows = featureMock.setup.rows;
                            featureMock.setup.rows = [{key:"network", name:"Network and VPN", status:"Available", decision:"pending", detail:"Device and VPN state comes from the shared network service."}];
                            featureMock.setup.noChanges=true;
                            featureMock.setup.open("network"); setupKeys.wait(20);
                            if(primary.label!=="Continue" || root.findItem(setupWindow.contentItem,"setupSkip").visible)throw Error("No-op step has redundant choices");
                            if(root.findItem(setupWindow.contentItem,"setupFileChanges").visible)throw Error("No-op claims file changes");
                            root.findItem(setupWindow.contentItem, "setupDetails").activated(); setupKeys.wait(10);
                            if (root.findItem(setupWindow.contentItem, "setupDiff").visible ||
                                    root.findItem(setupWindow.contentItem, "setupCommands").visible)
                                throw Error("No-op step shows empty change or command blocks");
                            root.findItem(setupWindow.contentItem, "setupDetails").activated();
                            wizard.grabToImage(result=>result.saveToFile(Quickshell.shellPath("ui-setup-network-"+root.step+".png"))); setupKeys.wait(60);
                            // Back must navigate; it must not discard a preview and trap the user on this step.
                            root.findItem(setupWindow.contentItem,"setupBack").trigger();
                            if(wizard.stage!=="welcome")throw Error("Back trapped on auto-preview step");
                            featureMock.setup.open("network");setupKeys.wait(10);
                            primary.trigger();setupKeys.wait(10);
                            if(wizard.stage!=="summary" || featureMock.setup.rows[0].decision!=="reviewed")throw Error("No-op continuation did not record review");
                            if (!root.findItem(wizard, "setupSummary-reviewed") || root.findItem(wizard, "setupSummary-later"))
                                throw Error("Reviewed features must appear under No changes needed");
                            featureMock.setup.preview={recovery:true,actionable:true,token:"recovery",seal:"seal",consequence:"Restore unchanged files",diff:"Restore saved file",commands:[]};
                            if(primary.label!=="Restore files")throw Error("Recovery lost explicit consent action");
                            root.findItem(setupWindow.contentItem,"setupBack").trigger();
                            if(featureMock.setup.preview || wizard.stage!=="summary")throw Error("Back did not cancel recovery");
                            featureMock.setup.noChanges=false;
                            featureMock.setup.rows=savedRows.map(r=>Object.assign({},r,{decision:"pending"}));

                }
                console.log("SETUP_UI_PASS");
            } catch(error) { console.log("SETUP_UI_FAIL", error, error.stack); }
            Qt.quit();
        }
    }
}

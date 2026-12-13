import QtQuick
import QtTest
import "../services/AppLaunch.js" as Launch
import "../services/WorkspaceLogic.js" as Workspace
TestCase {
    name: "AppLaunch"
    function test_trackThroughService() {
        const legacy=Launch.request(["steam.desktop"],false);
        verify(legacy.startsWith("exec uwsm app -t service "));
        verify(legacy.includes('-p "Environment=HL_INITIAL_WORKSPACE_TOKEN=$HL_INITIAL_WORKSPACE_TOKEN"'));
        verify(legacy.endsWith(" -- 'steam.desktop'"));
        const native = Launch.request(["steam.desktop"],true);
        verify(native.startsWith("function() if VELA_DESKTOP then VELA_DESKTOP.launch("));
        verify(native.includes(Workspace.luaString("'steam.desktop'")));
        verify(native.endsWith("else hl.exec_cmd(" + Workspace.luaString(legacy.slice(5)) + ") end end"));
    }
    function test_literalArguments() {
        compare(Launch.shellQuote("a'b $(touch /tmp/never) `false`; *.desktop"), "'a'\\''b $(touch /tmp/never) `false`; *.desktop'");
        verify(Launch.request(["app.desktop", "--new-window"],false).endsWith("'app.desktop' '--new-window'"));
    }
    function test_invalidArguments() {
        for(const argv of [[], ["bad\nname.desktop"], ["bad\rname"], ["bad\0name"], [null]])
            compare(Launch.request(argv,true), "");
    }
}

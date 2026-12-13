import QtQuick
import QtTest
import "../integrations/desktop/sddm/vela" as Vela

Item {
    id: fixture
    width: 1280; height: 800
    QtObject {
        id: sddm
        property int calls: 0
        property string submittedUser: ""
        property string submittedPassword: ""
        property int submittedSession: -1
        signal loginFailed()
        function login(user, password, index) {
            calls++;
            submittedUser = user; submittedPassword = password; submittedSession = index;
        }
    }
    QtObject { id: userModel; property string lastUser: "fixture" }
    ListModel {
        id: sessionModel
        property int lastIndex: 0
        ListElement { name: "Vela (Hyprland)" }
        ListElement { name: "Another session" }
    }
    Vela.Main { id: theme; anchors.fill: parent }
    TestCase {
        name: "SddmTheme"
        when: windowShown
        function test_lock_screen_layout_data() {
            return [{tag: "desktop", width: 1280, height: 800},
                {tag: "compact", width: 420, height: 320}];
        }
        function test_lock_screen_layout(data) {
            fixture.width = data.width;
            fixture.height = data.height;
            const clock = findChild(theme, "clock");
            const date = findChild(theme, "date");
            const username = findChild(theme, "username");
            const password = findChild(theme, "password");
            const sessions = findChild(theme, "sessions");
            compare(clock.font.family, "Adwaita Sans");
            compare(clock.font.pixelSize, 128);
            compare(clock.font.weight, Font.Light);
            compare(date.font.pixelSize, 21);
            compare(date.color, "#939393");
            compare(password.width, 324);
            compare(password.height, 58);
            compare(username.width, password.width);
            compare(username.height, password.height);
            compare(password.background.radius, 16);
            compare(password.background.color, "#000000");
            for (const [item, offset] of [[clock, -128], [date, -42], [username, 7], [password, 71]]) {
                const center = item.mapToItem(theme, item.width / 2, item.height / 2);
                fuzzyCompare(center.x, theme.width / 2, 1);
                fuzzyCompare(center.y, theme.height / 2 + offset * item.parent.scale, 1);
            }
            for (const [above, below] of [[date, username], [username, password], [password, sessions]]) {
                verify(above.mapToItem(theme, 0, above.height).y < below.mapToItem(theme, 0, 0).y,
                    above.objectName + " overlaps " + below.objectName);
            }
            for (const name of ["clock", "date", "username", "password", "sessions", "login"]) {
                const item = findChild(theme, name);
                const top = item.mapToItem(theme, 0, 0);
                const bottom = item.mapToItem(theme, item.width, item.height);
                verify(top.x >= 0 && top.y >= 0 && bottom.x <= theme.width && bottom.y <= theme.height, name);
            }
            fixture.width = 1280;
            fixture.height = 800;
        }
        function test_login_flow() {
            const user = findChild(theme, "username");
            const password = findChild(theme, "password");
            const sessions = findChild(theme, "sessions");
            const login = findChild(theme, "login");
            compare(user.text, "fixture");
            sessionModel.lastIndex = 99;
            compare(sessions.currentIndex, 0);
            sessionModel.lastIndex = 1;
            compare(sessions.currentIndex, 1);
            compare(password.echoMode, TextInput.Password);
            password.forceActiveFocus();
            tryCompare(password, "activeFocus", true);
            verify(password.showingPrompt);
            password.text = "fixture-secret";
            verify(!password.showingPrompt);
            sessions.currentIndex = 1;
            keyClick(Qt.Key_Return);
            compare(sddm.calls, 1);
            compare(sddm.submittedUser, "fixture");
            compare(sddm.submittedPassword, "fixture-secret");
            compare(sddm.submittedSession, 1);
            compare(password.text, "");
            verify(!login.enabled);
            theme.submit(); compare(sddm.calls, 1);
            sddm.loginFailed();
            verify(!theme.busy); verify(theme.message.length > 0);
            tryCompare(password, "activeFocus", true);
            verify(password.showingPrompt);
            user.text = " "; verify(!login.enabled);
            theme.submit(); compare(sddm.calls, 1);
            user.text = "fixture";
            sessions.currentIndex = -1; verify(!login.enabled);
            theme.submit(); compare(sddm.calls, 1);
            sessions.currentIndex = sessions.count; verify(!login.enabled);
            theme.submit(); compare(sddm.calls, 1);
            sessions.currentIndex = 0;
            user.forceActiveFocus(); keyClick(Qt.Key_Tab);
            tryCompare(password, "activeFocus", true);
            keyClick(Qt.Key_Tab);
            tryCompare(sessions, "activeFocus", true);
            keyClick(Qt.Key_Tab);
            tryCompare(login, "activeFocus", true);
        }
    }
}

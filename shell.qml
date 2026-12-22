//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io
import "launcher"
import "services"
import "services/LauncherCatalog.js" as Catalog
import "notifications"
import "osd"
import "." as ShellParts

ShellRoot {
    id: root
    function openLauncher(route) {
        if (setupWindow.visible) return;
        globalState.launcherOpen = true;
        if (!route) return;
        Qt.callLater(() => {
            if (setupWindow.visible || !globalState.launcherOpen) return;
            if (route.destination) globalState.openSettings(route.destination, route.anchor || "");
            else globalState.activePopover = route.page;
        });
    }

    // Package staging disables source watching; checkouts retain live reload.
    settings.watchFiles: true
    ShellParts.Theme {
        id: shellTheme
        lightTheme: shellPreferences.effectiveLightTheme
        oledBlack: shellPreferences.oledBlack
        reducedMotion: shellPreferences.reducedMotion
        textScale: shellPreferences.textScale
        highContrast: shellPreferences.highContrast
        largeTargets: shellPreferences.largeTargets
        fontFamily: shellPreferences.fontFamily || fontPalette.fontFamily
        fontPointSize: shellPreferences.fontPointSize
    }
    Preferences {
        emailService: mail
        id: shellPreferences
        colorSchemeError: shellAppearanceService.error
        desktopAppearance: shellDesktopAppearance
        iconOverrides: shellDesktopAppearance.iconPaths
    }
    AppearanceService { id: shellAppearanceService; preferences: shellPreferences }
    DesktopAppearanceService { id: shellDesktopAppearance; preferences: shellPreferences }

    WallpaperService { id: shellWallpaperService }
    WallpaperWindow { service: shellWallpaperService; animated: !shellTheme.reducedMotion }
    WindowService { id: shellWindowService; workspaceBackend: Backend }
    CaptureService { id: shellCaptureService; preferences: shellPreferences; onCaptureStarting: globalState.launcherOpen = false }
    ScreenshotToolbarWindow {
        id: screenshotToolbar
        theme: shellTheme; service: shellCaptureService
        onOpened: { globalState.launcherOpen = false; captureOsd.show = false; }
    }
    CaptureOsd {
        id: captureOsd
        theme: shellTheme; service: shellCaptureService
        onOpenCapture: screenshotToolbar.open()
        onOpenFolder: path => shellSystemActions.openLocalDirectory(path)
    }

    PowerService { id: shellPowerService }

    SessionSettingsService { id: shellSessionSettingsService }
    BatteryOsd { theme: shellTheme; service: shellPowerService; onOpenBattery: root.openLauncher(Catalog.ipcRoute("Battery")) }
    IntegrationService {
        id: shellIntegrationService
        audio: shellAudioService
        network: shellNetworkService
        bluetooth: shellBluetoothService
        brightness: shellBrightnessService
        night: shellNightLightService
    }
    SetupWindow { id: setupWindow; theme: shellTheme; integrations: shellIntegrationService; appState: globalState }

    BrightnessService { id: shellBrightnessService }
    NightLightService { id: shellNightLightService; preferences: shellPreferences }
    WorkspaceOsd { theme: shellTheme; service: shellWindowService }

    BrightnessOsd { theme: shellTheme; service: shellBrightnessService }
    AudioService { id: shellAudioService; preferences: shellPreferences }
    ShellParts.State { id: globalState }
    MediaService { id: shellMediaService }
    TrayService { id: shellTrayService; preferences: shellPreferences; vpnVisible: shellVpnService.visible }
    NetworkEvents { id: networkEvents }
    NetworkService { id: shellNetworkService; events: networkEvents }
    BluetoothService { id: shellBluetoothService }
    DisplayService { id: shellDisplayService }
    DisplayIdentifyOsd { theme: shellTheme; service: shellDisplayService }
    VpnService { id: shellVpnService; events: networkEvents }
    SystemActions { id: shellSystemActions; onFailed: root.openLauncher({page: "Power"}) }

    IpcHandler {
        target: "launcher"
        function reload(): void { Quickshell.reload(true) }
        function toggle(): void {
            if (globalState.launcherOpen) globalState.launcherOpen = false;
            else root.openLauncher(null);
        }
        function open(): void { root.openLauncher(null) }
        function close(): void { globalState.launcherOpen = false }
        function appearance(): void { root.openLauncher({destination: "appearance"}) }
        function power(): void { root.openLauncher({page: "Power"}) }
        function page(name: string): void {
            const route = Catalog.ipcRoute(name);
            if (route) root.openLauncher(route);
        }
    }
    IpcHandler {
        target: "capture"
        function open(): void { screenshotToolbar.open() }
        function close(): void { screenshotToolbar.close() }
        function screenshot(mode: string): void { shellCaptureService.captureDirect(mode) }
    }
    IpcHandler {
        target: "display"
        function identify(): void { shellDisplayService.identify(shellDisplayService.status.outputs) }
    }
    IpcHandler {
        target: "notifications"
        function open(): void { root.openLauncher({page: "Notifications"}) }
    }

    ReloadNotice { theme: shellTheme }
    NotificationWindow { id: shellNotificationCenter; theme: shellTheme; preferences: shellPreferences }
    EmailService { id: mail; preferences: shellPreferences; notifications: shellNotificationCenter; network: shellNetworkService }
    VolumeOsd { theme: shellTheme }

    IpcHandler {
        target: "media"
        function toggle(): void { shellMediaService.toggle() }
        function next(): void { shellMediaService.next() }
        function previous(): void { shellMediaService.previous() }
    }

    LauncherWindow {
        powerService: shellPowerService
        sessionSettingsService: shellSessionSettingsService
        onCaptureRequested: screenshotToolbar.open()
        captureService: shellCaptureService

        wallpaperService: shellWallpaperService
        integrationService: shellIntegrationService
        brightnessService: shellBrightnessService
        nightLightService: shellNightLightService
        theme: shellTheme
        preferences: shellPreferences
        mediaService: shellMediaService
        audioService: shellAudioService
        appState: globalState
        trayService: shellTrayService
        notificationCenter: shellNotificationCenter
        networkService: shellNetworkService
        bluetoothService: shellBluetoothService
        displayService: shellDisplayService
        vpnService: shellVpnService
        systemActions: shellSystemActions
    }
}

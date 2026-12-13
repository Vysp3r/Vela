/* Optional real-Wine fixture. Only run in the disposable test prefix/display. */
#include <windows.h>
#include <shellapi.h>

static LRESULT CALLBACK window_proc(HWND window, UINT message, WPARAM wp, LPARAM lp)
{
    if (message == WM_USER + 1 && lp == WM_RBUTTONUP) {
        HMENU menu = CreatePopupMenu();
        POINT point;
        AppendMenuA(menu, MF_STRING, 1, "Test menu");
        GetCursorPos(&point);
        SetForegroundWindow(window);
        TrackPopupMenu(menu, TPM_RIGHTBUTTON, point.x, point.y, 0, window, NULL);
        DestroyMenu(menu);
    }
    if (message == WM_ENTERIDLE && wp == MSGF_MENU) {
        DWORD written;
        const char result[] = "WINE_TRAY_MENU_PASS\n";
        WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), result, sizeof(result) - 1, &written, NULL);
    }
    return DefWindowProcA(window, message, wp, lp);
}

void mainCRTStartup(void)
{
    WNDCLASSA cls = {0};
    NOTIFYICONDATAA icon = {0};
    MSG message;
    cls.lpfnWndProc = window_proc;
    cls.hInstance = GetModuleHandleA(NULL);
    cls.lpszClassName = "VelaTrayFixture";
    RegisterClassA(&cls);
    HWND window = CreateWindowA(cls.lpszClassName, "Vela tray fixture", WS_OVERLAPPEDWINDOW,
                                0, 0, 200, 100, NULL, NULL, cls.hInstance, NULL);
    icon.cbSize = sizeof(icon);
    icon.hWnd = window;
    icon.uID = 1;
    icon.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    icon.uCallbackMessage = WM_USER + 1;
    icon.hIcon = LoadIconA(NULL, IDI_APPLICATION);
    lstrcpyA(icon.szTip, "Vela tray fixture");
    Shell_NotifyIconA(NIM_ADD, &icon);
    while (GetMessageA(&message, NULL, 0, 0)) {
        TranslateMessage(&message);
        DispatchMessageA(&message);
    }
    ExitProcess(0);
}

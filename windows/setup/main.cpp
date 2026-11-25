// RSS2 — instalador nativo (F3). Ventana con logo centrado, explicación,
// 8 pasos y progreso. Ejecuta rss2ctl install --progress-json (sin PowerShell).
// SPDX-License-Identifier: MIT

#include <windows.h>
#include <commctrl.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <gdiplus.h>
#include <atomic>
#include <string>
#include <string_view>
#include <thread>

#pragma comment(lib, "gdiplus.lib")
#pragma comment(lib, "comctl32.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "shlwapi.lib")
#pragma comment(lib, "advapi32.lib")
#pragma comment(lib, "user32.lib")
#pragma comment(lib, "gdi32.lib")

using namespace Gdiplus;

namespace {
constexpr wchar_t kClassName[] = L"RSS2SetupWindow";
constexpr int kSteps = 8;
constexpr UINT WM_APP_STEP = WM_APP + 10;
constexpr UINT WM_APP_DONE = WM_APP + 11;

const wchar_t* kStepLabels[kSteps] = {
    L"Comprobar requisitos",
    L"Copiar la aplicación",
    L"Generar configuración",
    L"Inicializar PostgreSQL",
    L"Base de datos y feeds",
    L"Registrar servicios",
    L"Verificar el sistema",
    L"Instalación completada",
};

HINSTANCE g_instance = nullptr;
HWND g_window = nullptr;
HWND g_install = nullptr;
HWND g_cancel = nullptr;
HWND g_progress = nullptr;
ULONG_PTR g_gdiplus = 0;
Image* g_logo = nullptr;
std::wstring g_exeDir;
std::wstring g_payload;
std::wstring g_appDir = L"C:\\Program Files\\RSS2";
std::wstring g_dataDir = L"C:\\ProgramData\\RSS2";
std::atomic<bool> g_running{false};
std::atomic<int> g_current{0};
std::atomic<int> g_percent{0};
bool g_done[kSteps]{};
bool g_success = false;
bool g_auto = false;

std::wstring ExeDirectory() {
    wchar_t path[MAX_PATH]{};
    GetModuleFileNameW(nullptr, path, MAX_PATH);
    PathRemoveFileSpecW(path);
    return path;
}

void CreateShortcut(const std::wstring& linkPath) {
    IShellLinkW* link = nullptr;
    if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
            IID_PPV_ARGS(&link)))) {
        return;
    }
    std::wstring exe = g_appDir + L"\\current\\RSS2.exe";
    std::wstring icon = g_appDir + L"\\current\\rss2.ico";
    std::wstring work = g_appDir + L"\\current";
    link->SetPath(exe.c_str());
    link->SetWorkingDirectory(work.c_str());
    link->SetIconLocation(icon.c_str(), 0);
    link->SetDescription(L"RSS2 — Agregador multilingüe de noticias RSS");
    IPersistFile* file = nullptr;
    if (SUCCEEDED(link->QueryInterface(IID_PPV_ARGS(&file)))) {
        file->Save(linkPath.c_str(), TRUE);
        file->Release();
    }
    link->Release();
}

void RegisterUninstall() {
    HKEY key = nullptr;
    if (RegCreateKeyExW(HKEY_LOCAL_MACHINE,
            L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\RSS2",
            0, nullptr, 0, KEY_WRITE, nullptr, &key, nullptr) != ERROR_SUCCESS) {
        return;
    }
    auto set = [&](const wchar_t* name, const std::wstring& value) {
        RegSetValueExW(key, name, 0, REG_SZ,
            reinterpret_cast<const BYTE*>(value.c_str()),
            static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
    };
    set(L"DisplayName", L"RSS2");
    set(L"DisplayVersion", L"1.0.0");
    set(L"Publisher", L"Dinámicas Electrónicas");
    set(L"InstallLocation", g_appDir);
    set(L"DisplayIcon", g_appDir + L"\\current\\rss2.ico");
    set(L"UninstallString", L"\"" + g_appDir + L"\\current\\bin\\rss2ctl.exe\" uninstall --app-dir \"" + g_appDir + L"\"");
    DWORD one = 1;
    RegSetValueExW(key, L"NoModify", 0, REG_DWORD, reinterpret_cast<const BYTE*>(&one), sizeof(one));
    RegSetValueExW(key, L"NoRepair", 0, REG_DWORD, reinterpret_cast<const BYTE*>(&one), sizeof(one));
    RegCloseKey(key);
}

void CreateShortcutsAndRegistry() {
    wchar_t path[MAX_PATH]{};
    if (SUCCEEDED(SHGetFolderPathW(nullptr, CSIDL_COMMON_PROGRAMS, nullptr, 0, path))) {
        std::wstring menu = std::wstring(path) + L"\\RSS2.lnk";
        CreateShortcut(menu);
    }
    if (SUCCEEDED(SHGetFolderPathW(nullptr, CSIDL_COMMON_DESKTOPDIRECTORY, nullptr, 0, path))) {
        std::wstring desktop = std::wstring(path) + L"\\RSS2.lnk";
        CreateShortcut(desktop);
    }
    RegisterUninstall();
}

std::wstring BuildCommand() {
    std::wstring ctl = g_exeDir + L"\\rss2ctl.exe";
    return L"\"" + ctl + L"\" install --payload \"" + g_payload +
           L"\" --version \"1.0.0\" --fresh --app-dir \"" + g_appDir +
           L"\" --data-dir \"" + g_dataDir + L"\" --progress-json";
}

int ParseIntAfter(const std::string& line, const char* key, int fallback) {
    auto pos = line.find(key);
    if (pos == std::string::npos) return fallback;
    pos += std::char_traits<char>::length(key);
    int value = 0;
    bool found = false;
    while (pos < line.size() && line[pos] >= '0' && line[pos] <= '9') {
        value = value * 10 + (line[pos] - '0');
        ++pos;
        found = true;
    }
    return found ? value : fallback;
}

void InstallThread(HWND window) {
    SECURITY_ATTRIBUTES sa{sizeof(sa), nullptr, TRUE};
    HANDLE readPipe = nullptr, writePipe = nullptr;
    if (!CreatePipe(&readPipe, &writePipe, &sa, 0)) {
        PostMessageW(window, WM_APP_DONE, 1, 0);
        return;
    }
    SetHandleInformation(readPipe, HANDLE_FLAG_INHERIT, 0);

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    si.hStdOutput = writePipe;
    si.hStdError = writePipe;
    si.hStdInput = nullptr;
    PROCESS_INFORMATION pi{};
    std::wstring command = BuildCommand();
    BOOL ok = CreateProcessW(nullptr, command.data(), nullptr, nullptr, TRUE,
        CREATE_NO_WINDOW, nullptr, g_exeDir.c_str(), &si, &pi);
    CloseHandle(writePipe);
    if (!ok) {
        CloseHandle(readPipe);
        PostMessageW(window, WM_APP_DONE, 1, 0);
        return;
    }

    std::string pending;
    char buffer[4096];
    DWORD read = 0;
    while (ReadFile(readPipe, buffer, sizeof(buffer), &read, nullptr) && read > 0) {
        pending.append(buffer, read);
        size_t start = 0;
        size_t newline = 0;
        while ((newline = pending.find('\n', start)) != std::string::npos) {
            std::string line = pending.substr(start, newline - start);
            start = newline + 1;
            if (line.find("\"step\"") == std::string::npos) continue;
            int step = ParseIntAfter(line, "\"step\":", 0);
            int percent = ParseIntAfter(line, "\"percent\":", 0);
            bool isDone = line.find("\"state\":\"done\"") != std::string::npos;
            if (step >= 1 && step <= kSteps) {
                if (isDone) {
                    PostMessageW(window, WM_APP_STEP, step | 0x100, percent);
                } else {
                    PostMessageW(window, WM_APP_STEP, step, percent);
                }
            }
        }
        pending.erase(0, start);
    }
    CloseHandle(readPipe);
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD code = 1;
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    PostMessageW(window, WM_APP_DONE, code, 0);
}

void DrawSteps(Graphics& g, int width) {
    Font font(L"Segoe UI", 15, FontStyleRegular, UnitPixel);
    Font smallFont(L"Segoe UI", 13, FontStyleRegular, UnitPixel);
    SolidBrush ink(Color(255, 24, 34, 44));
    SolidBrush muted(Color(255, 96, 108, 120));
    SolidBrush accent(Color(255, 8, 126, 120));
    SolidBrush white(Color(255, 255, 255, 255));
    Pen line(Color(255, 205, 215, 222), 1.5f);
    int current = g_current.load();
    for (int i = 0; i < kSteps; ++i) {
        int col = i % 2;
        int row = i / 2;
        float x = 64.0f + col * 400.0f;
        float y = 372.0f + row * 38.0f;
        RectF circle(x, y, 22.0f, 22.0f);
        if (g_done[i]) {
            g.FillEllipse(&accent, circle);
            g.DrawString(L"✓", -1, &smallFont, PointF(x + 4, y + 1), &white);
        } else if (i + 1 == current) {
            g.FillEllipse(&accent, circle);
            g.DrawString(std::to_wstring(i + 1).c_str(), -1, &smallFont, PointF(x + 7, y + 2), &white);
        } else {
            g.DrawEllipse(&line, circle);
            g.DrawString(std::to_wstring(i + 1).c_str(), -1, &smallFont, PointF(x + 7, y + 2), &muted);
        }
        SolidBrush* brush = g_done[i] ? &muted : (i + 1 == current ? &ink : &muted);
        g.DrawString(kStepLabels[i], -1, &font, PointF(x + 32.0f, y - 2.0f), brush);
    }
}

void Paint(HWND window) {
    PAINTSTRUCT ps{};
    HDC dc = BeginPaint(window, &ps);
    RECT client{};
    GetClientRect(window, &client);
    int width = client.right - client.left;
    {
        Graphics g(dc);
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
        SolidBrush bg(Color(255, 255, 255, 255));
        g.FillRectangle(&bg, 0, 0, width, client.bottom);
        if (g_logo) {
            int size = 240;
            int x = (width - size) / 2;
            g.DrawImage(g_logo, x, 22, size, size);
        }
        Font title(L"Segoe UI", 30, FontStyleBold, UnitPixel);
        Font body(L"Segoe UI", 15, FontStyleRegular, UnitPixel);
        Font status(L"Segoe UI", 14, FontStyleRegular, UnitPixel);
        SolidBrush ink(Color(255, 20, 32, 43));
        SolidBrush muted(Color(255, 83, 98, 115));
        SolidBrush accent(Color(255, 8, 126, 120));
        StringFormat center;
        center.SetAlignment(StringAlignmentCenter);
        g.DrawString(L"Instalación de RSS2", -1, &title, RectF(0, 268, (float)width, 42), &center, &ink);
        std::wstring intro =
            L"Agregador multilingüe de noticias RSS. Instala PostgreSQL, la API, los workers "
            L"de IA y la ventana de escritorio. La base de datos se crea desde cero y los "
            L"servicios quedan funcionando en segundo plano.";
        RectF introRect(84, 316, (float)width - 168, 50);
        StringFormat left;
        left.SetAlignment(StringAlignmentNear);
        g.DrawString(intro.c_str(), -1, &body, introRect, &left, &muted);
        DrawSteps(g, width);
        std::wstring text = g_running
            ? (g_current.load() > 0 ? L"Paso " + std::to_wstring(g_current.load()) + L" de 8" : L"Preparando la instalación…")
            : (g_success ? L"Instalación completada. RSS2 ya está disponible en el menú Inicio."
                         : L"Pulsa Instalar para comenzar.");
        g.DrawString(text.c_str(), -1, &status, PointF(64.0f, 536.0f), g_success ? &accent : &muted);
    }
    EndPaint(window, &ps);
}

void Layout(HWND window) {
    RECT client{};
    GetClientRect(window, &client);
    int width = client.right;
    if (g_progress) MoveWindow(g_progress, 64, 566, width - 128, 18, TRUE);
    if (g_install) MoveWindow(g_install, width - 330, 610, 190, 36, TRUE);
    if (g_cancel) MoveWindow(g_cancel, width - 130, 610, 100, 36, TRUE);
}

LRESULT CALLBACK WndProc(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    switch (message) {
    case WM_CREATE:
        g_window = window;
        g_progress = CreateWindowExW(0, PROGRESS_CLASSW, nullptr,
            WS_CHILD | WS_VISIBLE | PBS_SMOOTH, 0, 0, 0, 0, window, nullptr, g_instance, nullptr);
        g_install = CreateWindowExW(0, L"BUTTON", L"Instalar",
            WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON | BS_DEFPUSHBUTTON, 0, 0, 0, 0,
            window, (HMENU)1, g_instance, nullptr);
        g_cancel = CreateWindowExW(0, L"BUTTON", L"Cancelar",
            WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON, 0, 0, 0, 0, window, (HMENU)2, g_instance, nullptr);
        SendMessageW(g_progress, PBM_SETRANGE, 0, MAKELPARAM(0, 100));
        SendMessageW(g_progress, PBM_SETPOS, 0, 0);
        Layout(window);
        return 0;
    case WM_SIZE:
        Layout(window);
        return 0;
    case WM_PAINT:
        Paint(window);
        return 0;
    case WM_COMMAND:
        if (LOWORD(wParam) == 1 && !g_running) {
            EnableWindow(g_install, FALSE);
            EnableWindow(g_cancel, FALSE);
            for (int i = 0; i < kSteps; ++i) g_done[i] = false;
            g_success = false;
            g_current = 0;
            g_percent = 0;
            g_running = true;
            SendMessageW(g_progress, PBM_SETPOS, 0, 0);
            InvalidateRect(window, nullptr, TRUE);
            std::thread(InstallThread, window).detach();
        } else if (LOWORD(wParam) == 2) {
            if (g_running) {
                if (MessageBoxW(window, L"La instalación está en curso. ¿Cancelar?", L"RSS2",
                        MB_YESNO | MB_ICONQUESTION) == IDYES) {
                    DestroyWindow(window);
                }
            } else {
                DestroyWindow(window);
            }
        } else if (LOWORD(wParam) == 3) {
            DestroyWindow(window);
        }
        return 0;
    case WM_APP_STEP: {
        int step = (int)(wParam & 0xFF);
        bool done = (wParam & 0x100) != 0;
        g_current = step;
        if (done && step >= 1 && step <= kSteps) g_done[step - 1] = true;
        int percent = (int)lParam;
        if (percent < 0) percent = 0;
        if (percent > 100) percent = 100;
        if (percent == 0) percent = (step - 1) * 100 / kSteps;
        g_percent = percent;
        SendMessageW(g_progress, PBM_SETPOS, percent, 0);
        InvalidateRect(window, nullptr, TRUE);
        return 0;
    }
    case WM_APP_DONE: {
        int code = (int)wParam;
        g_running = false;
        EnableWindow(g_install, code == 0 ? FALSE : TRUE);
        EnableWindow(g_cancel, TRUE);
        if (code == 0) {
            g_success = true;
            for (int i = 0; i < kSteps; ++i) g_done[i] = true;
            g_current = kSteps;
            SendMessageW(g_progress, PBM_SETPOS, 100, 0);
            CreateShortcutsAndRegistry();
            SetWindowTextW(g_install, L"Cerrar");
            SetWindowLongPtrW(g_install, GWLP_ID, 3);
        } else {
            MessageBoxW(window,
                L"La instalación no se pudo completar. Revisa C:\\ProgramData\\RSS2\\logs.",
                L"RSS2", MB_OK | MB_ICONERROR);
        }
        InvalidateRect(window, nullptr, TRUE);
        return 0;
    }
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(window, message, wParam, lParam);
}
} // namespace

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int show) {
    g_instance = instance;
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    GdiplusStartupInput gdiInput;
    GdiplusStartup(&g_gdiplus, &gdiInput, nullptr);

    g_exeDir = ExeDirectory();
    g_payload = g_exeDir + L"\\payload";
    std::wstring logoPath = g_exeDir + L"\\rss2-logo.png";
    g_logo = Image::FromFile(logoPath.c_str());
    if (!g_logo || g_logo->GetLastStatus() != Ok) {
        delete g_logo;
        g_logo = nullptr;
    }

    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (argv) {
        for (int i = 1; i < argc; ++i) {
            std::wstring_view arg = argv[i];
            if (arg == L"--payload" && i + 1 < argc) g_payload = argv[++i];
            else if (arg == L"--app-dir" && i + 1 < argc) g_appDir = argv[++i];
            else if (arg == L"--data-dir" && i + 1 < argc) g_dataDir = argv[++i];
            else if (arg == L"--auto") g_auto = true;
        }
        LocalFree(argv);
    }

    INITCOMMONCONTROLSEX controls{sizeof(controls), ICC_PROGRESS_CLASS | ICC_STANDARD_CLASSES};
    InitCommonControlsEx(&controls);

    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = WndProc;
    wc.hInstance = instance;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1);
    wc.lpszClassName = kClassName;
    wc.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(1));
    wc.hIconSm = wc.hIcon;
    if (!RegisterClassExW(&wc)) return 1;

    HWND window = CreateWindowExW(0, kClassName, L"Instalación de RSS2",
        WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX,
        CW_USEDEFAULT, CW_USEDEFAULT, 900, 700, nullptr, nullptr, instance, nullptr);
    if (!window) return 1;
    ShowWindow(window, show);
    UpdateWindow(window);
    if (g_auto) PostMessageW(window, WM_COMMAND, 1, 0);

    MSG message{};
    while (GetMessageW(&message, nullptr, 0, 0) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    if (g_logo) delete g_logo;
    GdiplusShutdown(g_gdiplus);
    CoUninitialize();
    return 0;
}

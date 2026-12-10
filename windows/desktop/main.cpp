// SPDX-License-Identifier: MIT
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <winhttp.h>
#include <wrl.h>
#include <WebView2.h>

#include <filesystem>
#include <string>
#include <string_view>
#include <cstring>
#include <cwchar>
#include <utility>

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;
namespace fs = std::filesystem;

namespace {
// El origen es fijo a proposito: install.ps1 fija SERVER_PORT=8080 y
// SERVER_HOST=127.0.0.1, y rechaza instalar la ventana con otro puerto. La
// ventana no puede leer more-news.env (contiene SECRET_KEY y la contrasena de la
// base), asi que el puerto no es configurable sin recompilar.
constexpr std::wstring_view origin = L"http://127.0.0.1:8080";
constexpr UINT saveDownloadMessage = WM_APP + 1;
constexpr UINT showErrorMessage = WM_APP + 2;
constexpr UINT domReadyMessage = WM_APP + 3;
constexpr UINT appReadyMessage = WM_APP + 4;
constexpr UINT_PTR smokeTimer = 1;
constexpr UINT_PTR startupTimer = 2;
constexpr UINT_PTR readyTimer = 3;
bool smokeTest = false;
int exitCode = 0;
ComPtr<ICoreWebView2Controller> controller;
ComPtr<ICoreWebView2> webView;
ComPtr<ICoreWebView2DownloadStartingEventArgs> pendingDownload;
ComPtr<ICoreWebView2Deferral> pendingDownloadDeferral;

// Pantalla de carga nativa: se muestra mientras arranca WebView2 y la SPA.
bool splashVisible = true;
int splashStep = 0;       // 0 entorno, 1 servicio, 2 ventana, 3 interfaz
int splashPercent = 6;
ULONGLONG startupTick = 0;
bool serviceReady = false;
bool webViewStarted = false;
int readyPolls = 0;
int splashSecs = -1;
std::filesystem::path g_runtime;
std::filesystem::path g_profile;

// Agente de bandeja
constexpr UINT trayMessage = WM_APP + 20;
constexpr UINT_PTR alertsTimer = 4;
constexpr UINT kMenuOpen = 1;
constexpr UINT kMenuSystem = 2;
constexpr UINT kMenuAlerts = 3;
constexpr UINT kMenuNotifications = 4;
constexpr UINT kMenuStop = 5;
constexpr UINT kMenuExit = 6;
NOTIFYICONDATAW g_trayIcon{};
bool g_trayAdded = false;
bool g_quitting = false;
bool g_notifications = true;
int g_lastAlertID = 0;
bool g_alertsPrimed = false;

bool IsLocalPage(std::wstring_view uri) {
    return uri == origin || (uri.starts_with(origin) && uri[origin.size()] == L'/');
}

// El arg se compara con CommandLineToArgvW y no con lpCmdLine: cuando el
// ejecutable va entre comillas (C:\Program Files\MoreNews\MoreNews.exe), lpCmdLine
// empieza por un espacio y la comparacion exacta con "--smoke-test" fallaba
// silenciosamente (la app abria la ventana y no salia nunca).
bool HasSmokeTestFlag() {
    int count = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &count);
    if (!argv) return false;
    bool found = false;
    for (int i = 1; i < count && !found; ++i) {
        found = std::wstring_view(argv[i]) == L"--smoke-test";
    }
    LocalFree(argv);
    return found;
}

bool IsDesktopServiceReady() {
    HINTERNET session = WinHttpOpen(L"More News Desktop", WINHTTP_ACCESS_TYPE_NO_PROXY,
        WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!session) return false;
    WinHttpSetTimeouts(session, 500, 500, 500, 500);
    HINTERNET connection = WinHttpConnect(session, L"127.0.0.1", 8080, 0);
    HINTERNET request = connection ? WinHttpOpenRequest(connection, L"GET", L"/health",
        nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, 0) : nullptr;
    DWORD redirects = WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
    wchar_t marker[8]{};
    DWORD markerSize = sizeof(marker);
    DWORD status = 0;
    DWORD statusSize = sizeof(status);
    const bool ready = request && WinHttpSetOption(request, WINHTTP_OPTION_REDIRECT_POLICY, &redirects, sizeof(redirects)) &&
        WinHttpSendRequest(request, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(request, nullptr) &&
        WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
            WINHTTP_HEADER_NAME_BY_INDEX, &status, &statusSize, WINHTTP_NO_HEADER_INDEX) && status == 200 &&
        WinHttpQueryHeaders(request, WINHTTP_QUERY_CUSTOM, L"X-MoreNews-Desktop", marker, &markerSize, WINHTTP_NO_HEADER_INDEX) &&
        std::wstring_view(marker) == L"1";
    if (request) WinHttpCloseHandle(request);
    if (connection) WinHttpCloseHandle(connection);
    WinHttpCloseHandle(session);
    return ready;
}

void OpenExternal(HWND window, const std::wstring& uri) {
    if (uri.starts_with(L"https://") || uri.starts_with(L"http://")) {
        ShellExecuteW(window, L"open", uri.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
    }
}

void ResizeWebView(HWND window) {
    if (controller) {
        RECT bounds{};
        GetClientRect(window, &bounds);
        controller->put_Bounds(bounds);
    }
}

std::wstring WidenUtf8(const std::string& text) {
    if (text.empty()) return {};
    int size = MultiByteToWideChar(CP_UTF8, 0, text.c_str(), (int)text.size(), nullptr, 0);
    if (size <= 0) return {};
    std::wstring out(size, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, text.c_str(), (int)text.size(), out.data(), size);
    return out;
}

std::string JsonStringAfter(const std::string& json, const char* key) {
    const size_t pos = json.find(key);
    if (pos == std::string::npos) return {};
    size_t i = pos + std::strlen(key);
    std::string out;
    bool escaped = false;
    for (; i < json.size(); ++i) {
        const char ch = json[i];
        if (escaped) {
            out.push_back(ch);
            escaped = false;
            continue;
        }
        if (ch == '\\') {
            escaped = true;
            continue;
        }
        if (ch == '"') break;
        out.push_back(ch);
    }
    return out;
}

int JsonIntAfter(const std::string& json, const char* key) {
    const size_t pos = json.find(key);
    if (pos == std::string::npos) return 0;
    size_t i = pos + std::strlen(key);
    while (i < json.size() && (json[i] == ' ' || json[i] == '\t')) ++i;
    int value = 0;
    bool found = false;
    while (i < json.size() && json[i] >= '0' && json[i] <= '9') {
        value = value * 10 + (json[i] - '0');
        ++i;
        found = true;
    }
    return found ? value : 0;
}

bool HttpGetAgentAlerts(std::string& body) {
    HINTERNET session = WinHttpOpen(L"More News Agent", WINHTTP_ACCESS_TYPE_NO_PROXY,
        WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!session) return false;
    WinHttpSetTimeouts(session, 800, 800, 1500, 1500);
    HINTERNET connection = WinHttpConnect(session, L"127.0.0.1", 8080, 0);
    HINTERNET request = connection ? WinHttpOpenRequest(connection, L"GET", L"/api/agent/alerts",
        nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, 0) : nullptr;
    const bool ok = request &&
        WinHttpSendRequest(request, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(request, nullptr);
    if (ok) {
        DWORD available = 0;
        while (WinHttpQueryDataAvailable(request, &available) && available > 0 && body.size() < 8192) {
            std::string chunk(available, '\0');
            DWORD read = 0;
            if (!WinHttpReadData(request, chunk.data(), available, &read) || read == 0) break;
            chunk.resize(read);
            body += chunk;
        }
    }
    if (request) WinHttpCloseHandle(request);
    if (connection) WinHttpCloseHandle(connection);
    WinHttpCloseHandle(session);
    return ok;
}

void ShowBalloon(const wchar_t* title, const wchar_t* text) {
    if (!g_trayAdded) return;
    g_trayIcon.uFlags = NIF_INFO;
    g_trayIcon.dwInfoFlags = NIIF_INFO;
    wcsncpy_s(g_trayIcon.szInfoTitle, title, _TRUNCATE);
    wcsncpy_s(g_trayIcon.szInfo, text, _TRUNCATE);
    Shell_NotifyIconW(NIM_MODIFY, &g_trayIcon);
}

void AddTrayIcon(HWND window) {
    g_trayIcon.cbSize = sizeof(g_trayIcon);
    g_trayIcon.hWnd = window;
    g_trayIcon.uID = 1;
    g_trayIcon.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    g_trayIcon.uCallbackMessage = trayMessage;
    g_trayIcon.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(1));
    wcsncpy_s(g_trayIcon.szTip, L"More News — noticias y traducción", _TRUNCATE);
    g_trayAdded = Shell_NotifyIconW(NIM_ADD, &g_trayIcon) != FALSE;
}

void RemoveTrayIcon() {
    if (!g_trayAdded) return;
    Shell_NotifyIconW(NIM_DELETE, &g_trayIcon);
    g_trayAdded = false;
}

void ShowMainWindow(HWND window) {
    ShowWindow(window, SW_SHOW);
    ShowWindow(window, SW_RESTORE);
    SetForegroundWindow(window);
}

void NavigateTo(const wchar_t* url) {
    if (webView) webView->Navigate(url);
}

void PollAlerts(HWND window) {
    std::string body;
    if (!HttpGetAgentAlerts(body)) return;
    const int latest = JsonIntAfter(body, "\"latest_id\":");
    if (latest <= 0) return;
    if (!g_alertsPrimed) {
        g_lastAlertID = latest;
        g_alertsPrimed = true;
        return;
    }
    if (latest <= g_lastAlertID) return;
    g_lastAlertID = latest;
    if (!g_notifications) return;
    const std::string title = JsonStringAfter(body, "\"latest\":\"");
    const std::wstring wide = WidenUtf8(title);
    const std::wstring text = wide.empty() ? L"Hay una alerta nueva en More News." : (L"Nueva alerta: " + wide);
    ShowBalloon(L"More News", text.c_str());
}

void ShowTrayMenu(HWND window) {
    HMENU menu = CreatePopupMenu();
    if (!menu) return;
    AppendMenuW(menu, MF_STRING, kMenuOpen, L"Abrir More News");
    AppendMenuW(menu, MF_STRING, kMenuSystem, L"Panel System (workers)");
    AppendMenuW(menu, MF_STRING, kMenuAlerts, L"Alertas");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING | (g_notifications ? MF_CHECKED : 0), kMenuNotifications, L"Notificaciones");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, kMenuStop, L"Detener servicios y salir");
    AppendMenuW(menu, MF_STRING, kMenuExit, L"Salir (los servicios siguen)");
    POINT pt{};
    GetCursorPos(&pt);
    SetForegroundWindow(window);
    const int command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, pt.x, pt.y, 0, window, nullptr);
    DestroyMenu(menu);
    PostMessageW(window, WM_NULL, 0, 0);
    switch (command) {
        case kMenuOpen:
            ShowMainWindow(window);
            break;
        case kMenuSystem:
            ShowMainWindow(window);
            NavigateTo(L"http://127.0.0.1:8080/admin/workers");
            break;
        case kMenuAlerts:
            ShowMainWindow(window);
            NavigateTo(L"http://127.0.0.1:8080/alertas");
            break;
        case kMenuNotifications:
            g_notifications = !g_notifications;
            ShowBalloon(L"More News", g_notifications ? L"Notificaciones activadas." : L"Notificaciones silenciadas.");
            break;
        case kMenuStop: {
            wchar_t exe[MAX_PATH]{};
            GetModuleFileNameW(nullptr, exe, MAX_PATH);
            const auto ctl = fs::path(exe).parent_path() / L"bin" / L"more-newsctl.exe";
            const auto result = ShellExecuteW(window, L"runas", ctl.c_str(), L"services stop-all",
                nullptr, SW_HIDE);
            if (reinterpret_cast<INT_PTR>(result) <= 32) {
                ShowBalloon(L"More News", L"No se pudieron detener los servicios.");
                return;
            }
            g_quitting = true;
            DestroyWindow(window);
            break;
        }
        case kMenuExit:
            g_quitting = true;
            DestroyWindow(window);
            break;
        default:
            break;
    }
}

void Fail(HWND window, const wchar_t* message) {
    if (smokeTest) ExitProcess(1);
    exitCode = 1;
    if (window) {
        PostMessageW(window, showErrorMessage, 0, reinterpret_cast<LPARAM>(message));
    } else if (!smokeTest) {
        MessageBoxW(nullptr, message, L"More News", MB_OK | MB_ICONERROR);
    }
}

void SaveDownload(HWND window) {
    if (!pendingDownload) return;
    auto args = std::move(pendingDownload);
    auto deferral = std::move(pendingDownloadDeferral);

    LPWSTR suggested = nullptr;
    args->get_ResultFilePath(&suggested);
    const auto fileName = fs::path(suggested ? suggested : L"more-news-download").filename();
    CoTaskMemFree(suggested);

    ComPtr<IFileSaveDialog> dialog;
    ComPtr<IShellItem> selected;
    PWSTR path = nullptr;
    if (SUCCEEDED(CoCreateInstance(CLSID_FileSaveDialog, nullptr, CLSCTX_INPROC_SERVER,
            IID_PPV_ARGS(dialog.GetAddressOf())))) {
        dialog->SetTitle(L"Guardar archivo de More News");
        dialog->SetOptions(FOS_FORCEFILESYSTEM | FOS_OVERWRITEPROMPT | FOS_PATHMUSTEXIST | FOS_NOCHANGEDIR);
        dialog->SetFileName(fileName.c_str());
        if (SUCCEEDED(dialog->Show(window)) && SUCCEEDED(dialog->GetResult(selected.GetAddressOf()))) {
            selected->GetDisplayName(SIGDN_FILESYSPATH, &path);
        }
    }
    if (!path || FAILED(args->put_ResultFilePath(path))) args->put_Cancel(TRUE);
    CoTaskMemFree(path);
    deferral->Complete();
}

HRESULT ConfigureWebView(HWND window, ICoreWebView2Controller* created) {
    ComPtr<ICoreWebView2> view;
    HRESULT result = created->get_CoreWebView2(view.GetAddressOf());
    if (FAILED(result)) return result;
    webView = view;

    ComPtr<ICoreWebView2Settings> settings;
    result = view->get_Settings(settings.GetAddressOf());
    if (FAILED(result)) return result;
    settings->put_AreHostObjectsAllowed(FALSE);
    settings->put_IsWebMessageEnabled(FALSE);
    settings->put_AreDevToolsEnabled(FALSE);

    EventRegistrationToken token{};
    result = view->add_NavigationStarting(Callback<ICoreWebView2NavigationStartingEventHandler>(
        [window](ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* args) -> HRESULT {
            LPWSTR value = nullptr;
            args->get_Uri(&value);
            std::wstring uri = value ? value : L"";
            CoTaskMemFree(value);
            if (IsLocalPage(uri)) return S_OK;

            args->put_Cancel(TRUE);
            BOOL userInitiated = FALSE;
            args->get_IsUserInitiated(&userInitiated);
            if (userInitiated) OpenExternal(window, uri);
            return S_OK;
        }).Get(), &token);
    if (FAILED(result)) return result;

    result = view->add_NewWindowRequested(Callback<ICoreWebView2NewWindowRequestedEventHandler>(
        [window](ICoreWebView2* sender, ICoreWebView2NewWindowRequestedEventArgs* args) -> HRESULT {
            args->put_Handled(TRUE);
            BOOL userInitiated = FALSE;
            args->get_IsUserInitiated(&userInitiated);
            if (!userInitiated) return S_OK;

            LPWSTR value = nullptr;
            args->get_Uri(&value);
            std::wstring uri = value ? value : L"";
            CoTaskMemFree(value);
            if (IsLocalPage(uri)) return sender->Navigate(uri.c_str());
            OpenExternal(window, uri);
            return S_OK;
        }).Get(), &token);
    if (FAILED(result)) return result;

    ComPtr<ICoreWebView2_4> downloadView;
    result = view.As(&downloadView);
    if (FAILED(result)) return result;
    result = downloadView->add_DownloadStarting(Callback<ICoreWebView2DownloadStartingEventHandler>(
        [window](ICoreWebView2*, ICoreWebView2DownloadStartingEventArgs* args) -> HRESULT {
            ComPtr<ICoreWebView2DownloadOperation> operation;
            LPWSTR uri = nullptr;
            if (SUCCEEDED(args->get_DownloadOperation(operation.GetAddressOf())) && operation) {
                operation->get_Uri(&uri);
            }
            std::wstring_view source = uri ? uri : L"";
            if (source.starts_with(L"blob:")) source.remove_prefix(5);
            const bool local = IsLocalPage(source);
            CoTaskMemFree(uri);
            if (!local || pendingDownload || FAILED(args->GetDeferral(pendingDownloadDeferral.GetAddressOf()))) {
                return args->put_Cancel(TRUE);
            }

            args->put_Handled(TRUE);
            pendingDownload = args;
            // Show the modal dialog after returning from the WebView2 callback.
            if (!PostMessageW(window, saveDownloadMessage, 0, 0)) {
                args->put_Cancel(TRUE);
                pendingDownloadDeferral->Complete();
                pendingDownload.Reset();
                pendingDownloadDeferral.Reset();
            }
            return S_OK;
        }).Get(), &token);
    if (FAILED(result)) return result;

    if (!smokeTest) {
        ComPtr<ICoreWebView2_2> documentView;
        result = view.As(&documentView);
        if (SUCCEEDED(result)) {
            result = documentView->add_DOMContentLoaded(Callback<ICoreWebView2DOMContentLoadedEventHandler>(
                [window](ICoreWebView2*, ICoreWebView2DOMContentLoadedEventArgs*) -> HRESULT {
                    splashStep = 3;
                    splashPercent = 92;
                    InvalidateRect(window, nullptr, FALSE);
                    PostMessageW(window, domReadyMessage, 0, 0);
                    return S_OK;
                }).Get(), &token);
            if (FAILED(result)) return result;
        }
    }

    if (smokeTest) {
        ComPtr<ICoreWebView2_2> documentView;
        result = view.As(&documentView);
        if (FAILED(result)) return result;
        result = documentView->add_DOMContentLoaded(Callback<ICoreWebView2DOMContentLoadedEventHandler>(
            [window](ICoreWebView2* sender, ICoreWebView2DOMContentLoadedEventArgs*) -> HRESULT {
                return sender->ExecuteScript(L"Boolean(document.getElementById('root'))",
                    Callback<ICoreWebView2ExecuteScriptCompletedHandler>(
                        [](HRESULT status, LPCWSTR value) -> HRESULT {
                            const bool loaded = SUCCEEDED(status) && value && std::wstring_view(value) == L"true";
                            ExitProcess(loaded ? 0 : 1);
                            return S_OK;
                        }).Get());
            }).Get(), &token);
        if (FAILED(result)) return result;
    }

    controller = created;
    ResizeWebView(window);
    return view->Navigate(L"http://127.0.0.1:8080/");
}

void DrawCenteredText(HDC dc, const wchar_t* text, int y, int height, HFONT font,
        COLORREF color, const RECT& client) {
    HGDIOBJ old = SelectObject(dc, font);
    SetTextColor(dc, color);
    RECT r{0, y, client.right, y + height};
    DrawTextW(dc, text, -1, &r, DT_CENTER | DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS);
    SelectObject(dc, old);
}

void PaintSplash(HWND window, HDC dc) {
    RECT rc{};
    GetClientRect(window, &rc);
    HBRUSH bg = CreateSolidBrush(RGB(10, 14, 18));
    FillRect(dc, &rc, bg);
    DeleteObject(bg);

    const int cx = rc.right / 2;
    const int top = max(70, (rc.bottom - 520) / 2);
    SetBkMode(dc, TRANSPARENT);

    HBRUSH green = CreateSolidBrush(RGB(57, 255, 136));
    HPEN noPen = CreatePen(PS_NULL, 0, RGB(0, 0, 0));
    HGDIOBJ oldBrush = SelectObject(dc, green);
    HGDIOBJ oldPen = SelectObject(dc, noPen);
    RoundRect(dc, cx - 34, top, cx + 34, top + 68, 18, 18);
    SelectObject(dc, oldBrush);
    SelectObject(dc, oldPen);
    DeleteObject(green);
    DeleteObject(noPen);

    HFONT logoFont = CreateFontW(-30, 0, 0, 0, FW_BOLD, 0, 0, 0, DEFAULT_CHARSET, 0, 0, 0, 0, L"Segoe UI");
    HGDIOBJ oldFont = SelectObject(dc, logoFont);
    SetTextColor(dc, RGB(8, 30, 18));
    RECT logoRect{cx - 40, top, cx + 40, top + 68};
    DrawTextW(dc, L"R2", -1, &logoRect, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
    SelectObject(dc, oldFont);
    DeleteObject(logoFont);

    HFONT titleFont = CreateFontW(-34, 0, 0, 0, FW_SEMIBOLD, 0, 0, 0, DEFAULT_CHARSET, 0, 0, 0, 0, L"Segoe UI");
    HFONT statusFont = CreateFontW(-15, 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, 0, 0, L"Segoe UI");
    HFONT stepFont = CreateFontW(-14, 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, 0, 0, L"Segoe UI");
    HFONT hintFont = CreateFontW(-12, 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, 0, 0, L"Segoe UI");

    DrawCenteredText(dc, L"More News", top + 84, 44, titleFont, RGB(232, 240, 243), rc);

    const wchar_t* steps[4] = {
        L"Comprobando el entorno",
        L"Esperando al servicio local",
        L"Preparando la ventana",
        L"Cargando la interfaz",
    };
    const int stepTop = top + 190;
    for (int i = 0; i < 4; ++i) {
        const int y = stepTop + i * 34;
        const bool done = i < splashStep;
        const bool current = i == splashStep;
        if (done) {
            HBRUSH dot = CreateSolidBrush(RGB(57, 255, 136));
            HGDIOBJ ob = SelectObject(dc, dot);
            HGDIOBJ op = SelectObject(dc, GetStockObject(NULL_PEN));
            Ellipse(dc, cx - 190, y + 6, cx - 176, y + 20);
            SelectObject(dc, ob);
            SelectObject(dc, op);
            DeleteObject(dot);
        } else {
            HPEN ring = CreatePen(PS_SOLID, 2, current ? RGB(57, 255, 136) : RGB(58, 76, 84));
            HGDIOBJ op = SelectObject(dc, ring);
            HGDIOBJ ob = SelectObject(dc, GetStockObject(NULL_BRUSH));
            Ellipse(dc, cx - 190, y + 6, cx - 176, y + 20);
            SelectObject(dc, ob);
            SelectObject(dc, op);
            DeleteObject(ring);
        }
        HGDIOBJ old = SelectObject(dc, stepFont);
        SetTextColor(dc, done ? RGB(152, 172, 180) : (current ? RGB(232, 240, 243) : RGB(110, 128, 136)));
        RECT r{cx - 166, y, cx + 240, y + 26};
        DrawTextW(dc, steps[i], -1, &r, DT_LEFT | DT_SINGLELINE | DT_VCENTER);
        SelectObject(dc, old);
    }

    std::wstring status;
    switch (splashStep) {
        case 0:
            status = L"Comprobando el entorno de la aplicación…";
            break;
        case 1: {
            const int secs = static_cast<int>((GetTickCount64() - startupTick) / 1000);
            status = L"Esperando a que el servicio local responda… (" + std::to_wstring(secs) + L" s)";
            break;
        }
        case 2:
            status = L"Preparando la ventana de la aplicación… (" +
                std::to_wstring(splashSecs < 0 ? 0 : splashSecs) + L" s)";
            break;
        default:
            status = L"Cargando la interfaz… (" +
                std::to_wstring(splashSecs < 0 ? 0 : splashSecs) + L" s)";
            break;
    }
    DrawCenteredText(dc, status.c_str(), stepTop + 146, 24, statusFont, RGB(150, 170, 178), rc);

    const int barW = 420;
    const int barX = cx - barW / 2;
    const int barY = stepTop + 186;
    HBRUSH track = CreateSolidBrush(RGB(30, 42, 48));
    RECT trackRect{barX, barY, barX + barW, barY + 6};
    FillRect(dc, &trackRect, track);
    DeleteObject(track);
    int fill = barW * max(0, min(100, splashPercent)) / 100;
    if (fill > 0) {
        HBRUSH bar = CreateSolidBrush(RGB(57, 255, 136));
        RECT barRect{barX, barY, barX + fill, barY + 6};
        FillRect(dc, &barRect, bar);
        DeleteObject(bar);
    }
    DrawCenteredText(dc, L"La primera vez puede tardar unos segundos mientras se prepara WebView2.",
        barY + 24, 20, hintFont, RGB(96, 112, 120), rc);

    DeleteObject(titleFont);
    DeleteObject(statusFont);
    DeleteObject(stepFont);
    DeleteObject(hintFont);
}

void StartWebView(HWND window) {
    if (webViewStarted) return;
    webViewStarted = true;
    splashStep = 2;
    splashPercent = 55;
    InvalidateRect(window, nullptr, FALSE);

    HRESULT result = CreateCoreWebView2EnvironmentWithOptions(g_runtime.c_str(), g_profile.c_str(), nullptr,
        Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
            [window](HRESULT status, ICoreWebView2Environment* environment) -> HRESULT {
                if (!IsWindow(window)) return S_OK;
                if (FAILED(status) || !environment) {
                    Fail(window, L"More News no pudo iniciar WebView2. Repara la instalación.");
                    return S_OK;
                }
                splashPercent = 70;
                InvalidateRect(window, nullptr, FALSE);
                auto creation = environment->CreateCoreWebView2Controller(window,
                    Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                        [window](HRESULT status, ICoreWebView2Controller* created) -> HRESULT {
                            if (!IsWindow(window)) return S_OK;
                            if (FAILED(status) || !created) {
                                Fail(window, L"No se pudo abrir la ventana de More News.");
                                return S_OK;
                            }
                            created->put_IsVisible(FALSE);
                            if (FAILED(ConfigureWebView(window, created))) {
                                Fail(window, L"No se pudo abrir la ventana de More News.");
                            }
                            return S_OK;
                        }).Get());
                if (FAILED(creation)) Fail(window, L"No se pudo crear la ventana de More News.");
                return S_OK;
            }).Get());
    if (FAILED(result)) Fail(window, L"More News no pudo cargar WebView2.");
}

void UpdateStartup(HWND window) {
    const int secs = static_cast<int>((GetTickCount64() - startupTick) / 1000);
    if (serviceReady) {
        if (!splashVisible || secs == splashSecs) return;
        splashSecs = secs;
        if (splashStep == 2) splashPercent = 70 + min(15, secs / 3);
        if (splashStep >= 3) splashPercent = 92 + min(6, secs / 5);
        InvalidateRect(window, nullptr, FALSE);
        return;
    }
    if (IsDesktopServiceReady()) {
        serviceReady = true;
        StartWebView(window);
        return;
    }
    splashStep = 1;
    splashPercent = 10 + (secs > 40 ? 40 : secs);
    if (secs != splashSecs) {
        splashSecs = secs;
        InvalidateRect(window, nullptr, FALSE);
    }
    if (secs >= 120) {
        KillTimer(window, startupTimer);
        Fail(window, L"El servicio local de More News no responde. Comprueba que los servicios estén en marcha e inténtalo de nuevo.");
    }
}

LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    switch (message) {
        case trayMessage:
            switch (LOWORD(lParam)) {
                case WM_LBUTTONUP:
                case WM_LBUTTONDBLCLK:
                    ShowMainWindow(window);
                    break;
                case WM_RBUTTONUP:
                    ShowTrayMenu(window);
                    break;
                case NIN_BALLOONUSERCLICK:
                    ShowMainWindow(window);
                    NavigateTo(L"http://127.0.0.1:8080/alertas");
                    break;
                default:
                    break;
            }
            return 0;
        case WM_SIZE:
            ResizeWebView(window);
            return 0;
        case WM_ERASEBKGND:
            return 1;
        case WM_PAINT: {
            PAINTSTRUCT ps{};
            HDC dc = BeginPaint(window, &ps);
            if (splashVisible) {
                PaintSplash(window, dc);
            } else {
                RECT rc{};
                GetClientRect(window, &rc);
                HBRUSH bg = CreateSolidBrush(RGB(10, 14, 18));
                FillRect(dc, &rc, bg);
                DeleteObject(bg);
            }
            EndPaint(window, &ps);
            return 0;
        }
        case domReadyMessage:
            SetTimer(window, readyTimer, 300, nullptr);
            return 0;
        case appReadyMessage:
            splashVisible = false;
            KillTimer(window, readyTimer);
            if (controller) {
                controller->put_IsVisible(TRUE);
                ResizeWebView(window);
            }
            InvalidateRect(window, nullptr, TRUE);
            return 0;
        case saveDownloadMessage:
            SaveDownload(window);
            return 0;
        case showErrorMessage:
            if (!smokeTest) MessageBoxW(window, reinterpret_cast<const wchar_t*>(lParam), L"More News", MB_OK | MB_ICONERROR);
            DestroyWindow(window);
            return 0;
        case WM_TIMER:
            if (wParam == smokeTimer) {
                Fail(window, L"Tiempo de espera agotado al abrir More News.");
            } else if (wParam == startupTimer) {
                UpdateStartup(window);
            } else if (wParam == alertsTimer) {
                PollAlerts(window);
            } else if (wParam == readyTimer) {
                if (webView) {
                    webView->ExecuteScript(
                        L"Boolean(document.getElementById('root') && document.getElementById('root').childElementCount > 0)",
                        Callback<ICoreWebView2ExecuteScriptCompletedHandler>(
                            [window](HRESULT status, LPCWSTR value) -> HRESULT {
                                if (SUCCEEDED(status) && value && std::wstring_view(value) == L"true") {
                                    PostMessageW(window, appReadyMessage, 0, 0);
                                }
                                return S_OK;
                            }).Get());
                }
                if (++readyPolls > 100) {
                    KillTimer(window, readyTimer);
                    PostMessageW(window, appReadyMessage, 0, 0);
                }
            }
            return 0;
        case WM_CLOSE:
            if (g_quitting) {
                return DefWindowProcW(window, message, wParam, lParam);
            }
            if (MessageBoxW(window,
                    L"¿Cerrar la ventana de More News?\n\nMore News seguirá funcionando en la bandeja de Windows: la traducción y el procesamiento de noticias continúan.\n\nPulsa el icono de More News para abrir o configurar los workers.",
                    L"More News", MB_YESNO | MB_ICONQUESTION) == IDYES) {
                ShowWindow(window, SW_HIDE);
                ShowBalloon(L"More News sigue funcionando",
                    L"La traducción y el procesamiento de noticias están operativos. Pulsa el icono para configurar.");
            }
            return 0;
        case WM_DESTROY:
            RemoveTrayIcon();
            KillTimer(window, alertsTimer);
            KillTimer(window, smokeTimer);
            KillTimer(window, startupTimer);
            KillTimer(window, readyTimer);
            if (pendingDownload) {
                pendingDownload->put_Cancel(TRUE);
                pendingDownloadDeferral->Complete();
                pendingDownload.Reset();
                pendingDownloadDeferral.Reset();
            }
            if (controller) controller->Close();
            controller.Reset();
            PostQuitMessage(exitCode);
            return 0;
        default:
            return DefWindowProcW(window, message, wParam, lParam);
    }
}
} // namespace

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int show) {
    smokeTest = HasSmokeTestFlag();
    wchar_t exePath[32768]{};
    const DWORD length = GetModuleFileNameW(nullptr, exePath, ARRAYSIZE(exePath));
    if (length == 0 || length >= ARRAYSIZE(exePath)) return 1;
    g_runtime = fs::path(exePath).parent_path() / L"webview2";
    if (GetFileAttributesW((g_runtime / L"msedgewebview2.exe").c_str()) == INVALID_FILE_ATTRIBUTES) {
        Fail(nullptr, L"Falta el runtime de More News. Vuelve a ejecutar el instalador para repararlo.");
        return 1;
    }

    if (FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) return 1;
    PWSTR localData = nullptr;
    if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &localData))) {
        CoUninitialize();
        return 1;
    }
    g_profile = fs::path(localData) / L"MoreNews" / L"WebView2";
    CoTaskMemFree(localData);

    int argCount = 0;
    LPWSTR* args = CommandLineToArgvW(GetCommandLineW(), &argCount);
    if (args) {
        for (int i = 1; i + 1 < argCount; ++i) {
            if (std::wstring_view(args[i]) == L"--profile") {
                g_profile = args[i + 1];
                ++i;
            }
        }
        LocalFree(args);
    }

    WNDCLASSW wc{};
    wc.lpfnWndProc = WindowProc;
    wc.hInstance = instance;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = nullptr;
    wc.lpszClassName = L"MoreNewsDesktop";
    wc.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(1));
    if (!RegisterClassW(&wc)) {
        CoUninitialize();
        return 1;
    }
    HWND window = CreateWindowExW(0, wc.lpszClassName, L"More News",
        WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
        CW_USEDEFAULT, CW_USEDEFAULT, 1280, 850, nullptr, nullptr, instance, nullptr);
    if (!window) {
        CoUninitialize();
        return 1;
    }
    if (smokeTest) {
        splashVisible = false;
        if (!IsDesktopServiceReady()) {
            Fail(nullptr, L"El servicio local de More News aún no está disponible. Vuelve a abrir la aplicación en unos segundos.");
            CoUninitialize();
            return 1;
        }
        SetTimer(window, smokeTimer, 60000, nullptr);
        StartWebView(window);
    } else {
        ShowWindow(window, show);
        UpdateWindow(window);
        AddTrayIcon(window);
        SetTimer(window, alertsTimer, 60000, nullptr);
        startupTick = GetTickCount64();
        splashStep = 0;
        splashPercent = 6;
        SetTimer(window, startupTimer, 300, nullptr);
    }

    MSG message{};
    while (GetMessageW(&message, nullptr, 0, 0) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    CoUninitialize();
    return static_cast<int>(message.wParam);
}

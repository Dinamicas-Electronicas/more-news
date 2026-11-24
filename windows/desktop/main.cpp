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
#include <utility>

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;
namespace fs = std::filesystem;

namespace {
// El origen es fijo a proposito: install.ps1 fija SERVER_PORT=8080 y
// SERVER_HOST=127.0.0.1, y rechaza instalar la ventana con otro puerto. La
// ventana no puede leer rss2.env (contiene SECRET_KEY y la contrasena de la
// base), asi que el puerto no es configurable sin recompilar.
constexpr std::wstring_view origin = L"http://127.0.0.1:8080";
constexpr UINT saveDownloadMessage = WM_APP + 1;
constexpr UINT showErrorMessage = WM_APP + 2;
constexpr UINT_PTR smokeTimer = 1;
bool smokeTest = false;
int exitCode = 0;
ComPtr<ICoreWebView2Controller> controller;
ComPtr<ICoreWebView2DownloadStartingEventArgs> pendingDownload;
ComPtr<ICoreWebView2Deferral> pendingDownloadDeferral;

bool IsLocalPage(std::wstring_view uri) {
    return uri == origin || (uri.starts_with(origin) && uri[origin.size()] == L'/');
}

// El arg se compara con CommandLineToArgvW y no con lpCmdLine: cuando el
// ejecutable va entre comillas (C:\Program Files\RSS2\RSS2.exe), lpCmdLine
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
    HINTERNET session = WinHttpOpen(L"RSS2 Desktop", WINHTTP_ACCESS_TYPE_NO_PROXY,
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
        WinHttpQueryHeaders(request, WINHTTP_QUERY_CUSTOM, L"X-RSS2-Desktop", marker, &markerSize, WINHTTP_NO_HEADER_INDEX) &&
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

void Fail(HWND window, const wchar_t* message) {
    if (smokeTest) ExitProcess(1);
    exitCode = 1;
    if (window) {
        PostMessageW(window, showErrorMessage, 0, reinterpret_cast<LPARAM>(message));
    } else if (!smokeTest) {
        MessageBoxW(nullptr, message, L"RSS2", MB_OK | MB_ICONERROR);
    }
}

void SaveDownload(HWND window) {
    if (!pendingDownload) return;
    auto args = std::move(pendingDownload);
    auto deferral = std::move(pendingDownloadDeferral);

    LPWSTR suggested = nullptr;
    args->get_ResultFilePath(&suggested);
    const auto fileName = fs::path(suggested ? suggested : L"rss2-download").filename();
    CoTaskMemFree(suggested);

    ComPtr<IFileSaveDialog> dialog;
    ComPtr<IShellItem> selected;
    PWSTR path = nullptr;
    if (SUCCEEDED(CoCreateInstance(CLSID_FileSaveDialog, nullptr, CLSCTX_INPROC_SERVER,
            IID_PPV_ARGS(dialog.GetAddressOf())))) {
        dialog->SetTitle(L"Guardar archivo de RSS2");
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

LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    switch (message) {
        case WM_SIZE:
            ResizeWebView(window);
            return 0;
        case saveDownloadMessage:
            SaveDownload(window);
            return 0;
        case showErrorMessage:
            if (!smokeTest) MessageBoxW(window, reinterpret_cast<const wchar_t*>(lParam), L"RSS2", MB_OK | MB_ICONERROR);
            DestroyWindow(window);
            return 0;
        case WM_TIMER:
            if (wParam == smokeTimer) Fail(window, L"Tiempo de espera agotado al abrir RSS2.");
            return 0;
        case WM_DESTROY:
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
    const auto runtime = fs::path(exePath).parent_path() / L"webview2";
    if (GetFileAttributesW((runtime / L"msedgewebview2.exe").c_str()) == INVALID_FILE_ATTRIBUTES) {
        Fail(nullptr, L"Falta el runtime de RSS2. Vuelve a ejecutar el instalador para repararlo.");
        return 1;
    }

    if (!IsDesktopServiceReady()) {
        Fail(nullptr, L"El servicio local de RSS2 aún no está disponible. Vuelve a abrir la aplicación en unos segundos.");
        return 1;
    }

    if (FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) return 1;
    PWSTR localData = nullptr;
    if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &localData))) {
        CoUninitialize();
        return 1;
    }
    const auto profile = fs::path(localData) / L"RSS2" / L"WebView2";
    CoTaskMemFree(localData);

    WNDCLASSW wc{};
    wc.lpfnWndProc = WindowProc;
    wc.hInstance = instance;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = GetSysColorBrush(COLOR_WINDOW);
    wc.lpszClassName = L"RSS2Desktop";
    if (!RegisterClassW(&wc)) {
        CoUninitialize();
        return 1;
    }
    HWND window = CreateWindowExW(0, wc.lpszClassName, L"RSS2", WS_OVERLAPPEDWINDOW,
        CW_USEDEFAULT, CW_USEDEFAULT, 1280, 850, nullptr, nullptr, instance, nullptr);
    if (!window) {
        CoUninitialize();
        return 1;
    }
    if (smokeTest) {
        SetTimer(window, smokeTimer, 60000, nullptr);
    } else {
        ShowWindow(window, show);
    }

    HRESULT result = CreateCoreWebView2EnvironmentWithOptions(runtime.c_str(), profile.c_str(), nullptr,
        Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
            [window](HRESULT status, ICoreWebView2Environment* environment) -> HRESULT {
                if (!IsWindow(window)) return S_OK;
                if (FAILED(status) || !environment) {
                    Fail(window, L"RSS2 no pudo iniciar WebView2. Repara la instalación.");
                    return S_OK;
                }
                auto creation = environment->CreateCoreWebView2Controller(window,
                    Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                        [window](HRESULT status, ICoreWebView2Controller* created) -> HRESULT {
                            if (IsWindow(window) && (FAILED(status) || !created || FAILED(ConfigureWebView(window, created)))) {
                                Fail(window, L"No se pudo abrir la ventana de RSS2.");
                            }
                            return S_OK;
                        }).Get());
                if (FAILED(creation)) Fail(window, L"No se pudo crear la ventana de RSS2.");
                return S_OK;
            }).Get());
    if (FAILED(result)) Fail(window, L"RSS2 no pudo cargar WebView2.");

    MSG message{};
    while (GetMessageW(&message, nullptr, 0, 0) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    CoUninitialize();
    return static_cast<int>(message.wParam);
}

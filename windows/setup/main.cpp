// More News — instalador nativo (F3). Ventana con logo centrado, explicación,
// 8 pasos y progreso. Ejecuta more-newsctl install --progress-json (sin PowerShell).
// SPDX-License-Identifier: MIT

#include <windows.h>
#include <commctrl.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <gdiplus.h>
#include <atomic>
#include <deque>
#include <fstream>
#include <mutex>
#include <string>
#include <string.h>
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
constexpr wchar_t kClassName[] = L"MoreNewsSetupWindow";
constexpr int kSteps = 8;
constexpr UINT WM_APP_STEP = WM_APP + 10;
constexpr UINT WM_APP_DONE = WM_APP + 11;
constexpr UINT WM_APP_LINE = WM_APP + 12;

const wchar_t* kStepLabels[kSteps] = {
    L"Comprobar requisitos",
    L"Preparar la aplicación",
    L"Generar configuración",
    L"Inicializar PostgreSQL",
    L"Base de datos y feeds",
    L"Registrar servicios",
    L"Verificar el sistema",
    L"Instalación completada",
};

// Qué hace cada paso, en lenguaje claro. Se muestra bajo los pasos mientras
// se ejecuta la instalación.
const wchar_t* kStepDetails[kSteps] = {
    L"Comprueba permisos de administrador, espacio en disco y que el paquete de instalación esté completo.",
    L"Descarga los componentes desde el servidor, verifica su SHA-256 y los prepara en Program Files. Puede tardar varios minutos.",
    L"Genera contraseñas seguras y el archivo de configuración que usarán la API y los servicios.",
    L"Crea el clúster de PostgreSQL y arranca el servidor de base de datos en el puerto interno.",
    L"Crea las tablas del esquema y siembra países, idiomas, categorías, topics y los feeds iniciales.",
    L"Instala y arranca los 12 servicios de Windows: API, ingestor, traductor, NER, embeddings y más.",
    L"Comprueba que la API responde en /health y que todos los servicios están en ejecución.",
    L"Guarda los accesos directos y la entrada de desinstalación para abrir More News desde el menú Inicio.",
};

const wchar_t* kUninstallLabels[16] = {
    L"Servidor / API", L"Ingestor RSS", L"PostgreSQL", L"Scraper",
    L"Discovery", L"Topics", L"Wiki", L"Clustering",
    L"Langdetect", L"NER", L"Embeddings", L"Traductor",
    L"Aplicación", L"Datos y BD", L"Accesos", L"Registro",
};

const wchar_t* kUninstallDetails[16] = {
    L"Detiene la API y la interfaz web.",
    L"Detiene el ingestor de feeds RSS.",
    L"Detiene el servidor PostgreSQL.",
    L"Detiene el scraper de contenido.",
    L"Detiene el descubrimiento de feeds.",
    L"Detiene el clasificador de topics.",
    L"Detiene los resúmenes de Wikipedia.",
    L"Detiene la agrupación de eventos.",
    L"Detiene el detector de idioma.",
    L"Detiene el NER de entidades.",
    L"Detiene los embeddings.",
    L"Detiene el traductor NLLB.",
    L"Borra los binarios, PostgreSQL y los modelos de IA.",
    L"Elimina la base de datos y la configuración.",
    L"Quita los accesos del menú Inicio y el escritorio.",
    L"Quita la entrada de Aplicaciones instaladas.",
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
std::wstring g_toolsDir;
std::wstring g_ctlPath;
std::wstring g_appDir = L"C:\\Program Files\\MoreNews";
std::wstring g_dataDir = L"C:\\ProgramData\\MoreNews";
std::atomic<bool> g_running{false};
std::atomic<int> g_current{0};
std::atomic<int> g_percent{0};
std::atomic<HANDLE> g_child{nullptr};
bool g_done[kSteps]{};
bool g_success = false;
bool g_failed = false;
bool g_auto = false;
bool g_uninstall = false;
std::wstring g_online;
constexpr wchar_t kDefaultOnline[] = L"https://dl.dinamicaselectronicas.com/1.0.0";
const wchar_t** g_stepLabels = kStepLabels;
const wchar_t** g_stepDetails = kStepDetails;
int g_stepCount = kSteps;
std::wstring g_lastError;
std::wstring g_detail;
std::deque<std::wstring> g_pending;
std::mutex g_lineMutex;
ULONGLONG g_lastLineTick = 0;

std::wstring Widen(const std::string& text) {
    if (text.empty()) return {};
    UINT cp = CP_UTF8;
    int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
        text.c_str(), (int)text.size(), nullptr, 0);
    if (size <= 0) {
        // Algunos hijos (WinSW, psql) escriben en la página ANSI/OEM.
        cp = CP_ACP;
        size = MultiByteToWideChar(cp, 0, text.c_str(), (int)text.size(), nullptr, 0);
    }
    if (size <= 0) return {};
    std::wstring out(size, L'\0');
    MultiByteToWideChar(cp, 0, text.c_str(), (int)text.size(), out.data(), size);
    return out;
}

std::string Narrow(const std::wstring& text) {
    if (text.empty()) return {};
    int size = WideCharToMultiByte(CP_UTF8, 0, text.c_str(), (int)text.size(),
        nullptr, 0, nullptr, nullptr);
    std::string out(size, '\0');
    WideCharToMultiByte(CP_UTF8, 0, text.c_str(), (int)text.size(),
        out.data(), size, nullptr, nullptr);
    return out;
}

std::wstring ExeDirectory() {
    wchar_t path[MAX_PATH]{};
    GetModuleFileNameW(nullptr, path, MAX_PATH);
    PathRemoveFileSpecW(path);
    return path;
}

// Extrae un recurso RCDATA (motor more-newsctl y logo) para que el instalador sea
// un único ejecutable sin ficheros auxiliares.
bool ExtractResource(HINSTANCE instance, int id, const std::wstring& path) {
    HRSRC resource = FindResourceW(instance, MAKEINTRESOURCEW(id), RT_RCDATA);
    if (!resource) return false;
    const DWORD size = SizeofResource(instance, resource);
    HGLOBAL loaded = LoadResource(instance, resource);
    if (!loaded) return false;
    const void* data = LockResource(loaded);
    if (!data || size == 0) return false;
    HANDLE file = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr,
        CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) return false;
    DWORD written = 0;
    const BOOL ok = WriteFile(file, data, size, &written, nullptr);
    CloseHandle(file);
    return ok && written == size;
}

void CreateShortcut(const std::wstring& linkPath) {
    IShellLinkW* link = nullptr;
    if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
            IID_PPV_ARGS(&link)))) {
        return;
    }
    std::wstring exe = g_appDir + L"\\current\\MoreNews.exe";
    std::wstring icon = g_appDir + L"\\current\\more-news.ico";
    std::wstring work = g_appDir + L"\\current";
    link->SetPath(exe.c_str());
    link->SetWorkingDirectory(work.c_str());
    link->SetIconLocation(icon.c_str(), 0);
    link->SetDescription(L"More News — Agregador multilingüe de noticias RSS");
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
            L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\MoreNews",
            0, nullptr, 0, KEY_WRITE, nullptr, &key, nullptr) != ERROR_SUCCESS) {
        return;
    }
    auto set = [&](const wchar_t* name, const std::wstring& value) {
        RegSetValueExW(key, name, 0, REG_SZ,
            reinterpret_cast<const BYTE*>(value.c_str()),
            static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
    };
    set(L"DisplayName", L"More News");
    set(L"DisplayVersion", L"1.0.0");
    set(L"Publisher", L"Dinámicas Electrónicas");
    set(L"InstallLocation", g_appDir);
    set(L"DisplayIcon", g_appDir + L"\\current\\more-news.ico");
    set(L"UninstallString", L"\"" + g_appDir + L"\\uninstall.exe\" --uninstall --auto --app-dir \"" + g_appDir + L"\"");
    set(L"QuietUninstallString", L"\"" + g_appDir + L"\\uninstall.exe\" --uninstall --auto --app-dir \"" + g_appDir + L"\"");
    DWORD one = 1;
    RegSetValueExW(key, L"NoModify", 0, REG_DWORD, reinterpret_cast<const BYTE*>(&one), sizeof(one));
    RegSetValueExW(key, L"NoRepair", 0, REG_DWORD, reinterpret_cast<const BYTE*>(&one), sizeof(one));
    RegCloseKey(key);
}

void CreateShortcutsAndRegistry() {
    // El desinstalador de Windows es una copia de este ejecutable, con el mismo
    // manifiesto requireAdministrator: Configuración -> Aplicaciones lo lanza
    // con UAC y muestra el progreso nativo.
    wchar_t self[MAX_PATH]{};
    GetModuleFileNameW(nullptr, self, MAX_PATH);
    std::wstring dest = g_appDir + L"\\uninstall.exe";
    if (_wcsicmp(self, dest.c_str()) != 0) {
        CopyFileW(self, dest.c_str(), FALSE);
    }
    // El desinstalador necesita el logo junto a él.
    std::wstring logoSrc = g_exeDir + L"\\more-news-logo.png";
    std::wstring logoDst = g_appDir + L"\\more-news-logo.png";
    if (_wcsicmp(logoSrc.c_str(), logoDst.c_str()) != 0) {
        CopyFileW(logoSrc.c_str(), logoDst.c_str(), FALSE);
    }
    wchar_t path[MAX_PATH]{};
    if (SUCCEEDED(SHGetFolderPathW(nullptr, CSIDL_COMMON_PROGRAMS, nullptr, 0, path))) {
        std::wstring menu = std::wstring(path) + L"\\MoreNews.lnk";
        CreateShortcut(menu);
    }
    if (SUCCEEDED(SHGetFolderPathW(nullptr, CSIDL_COMMON_DESKTOPDIRECTORY, nullptr, 0, path))) {
        std::wstring desktop = std::wstring(path) + L"\\MoreNews.lnk";
        CreateShortcut(desktop);
    }
    RegisterUninstall();
}

std::wstring BuildCommand() {
    if (g_uninstall) {
        std::wstring ctl = g_appDir + L"\\current\\bin\\more-newsctl.exe";
        if (GetFileAttributesW(ctl.c_str()) == INVALID_FILE_ATTRIBUTES) {
            ctl = g_ctlPath;
        }
        return L"\"" + ctl + L"\" uninstall --app-dir \"" + g_appDir + L"\" --progress-json";
    }
    std::wstring ctl = g_ctlPath;
    if (!g_online.empty()) {
        return L"\"" + ctl + L"\" install --online \"" + g_online +
               L"\" --version \"1.0.0\" --fresh --app-dir \"" + g_appDir +
               L"\" --data-dir \"" + g_dataDir + L"\" --progress-json";
    }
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

bool Interesting(const std::string& line) {
    if (line.empty() || line.size() > 200) return false;
    if (line.rfind("==", 0) == 0 || line.rfind("CMD ", 0) == 0) return false;
    if (line.rfind("proceso ", 0) == 0) return false;
    if (line.find(" INFO ") != std::string::npos) return false;   // WinSW
    if (line.find("Service '") != std::string::npos) return false;
    if (line.find("WARN") != std::string::npos) return false;
    return true;
}

void PumpDetail(HWND window) {
    if (GetTickCount64() - g_lastLineTick < 650) return;
    std::wstring next;
    {
        std::lock_guard<std::mutex> lock(g_lineMutex);
        if (!g_pending.empty()) {
            next = g_pending.front();
            g_pending.pop_front();
        }
    }
    if (next.empty()) return;
    g_detail = next;
    g_lastLineTick = GetTickCount64();
    InvalidateRect(window, nullptr, FALSE);
}

void InstallThread(HWND window) {
    std::ofstream log(g_exeDir + L"\\setup.log", std::ios::app);
    log << "== install ==\n";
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
    HANDLE nul = CreateFileW(L"NUL", GENERIC_READ,
        FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_EXISTING, 0, nullptr);
    si.hStdOutput = writePipe;
    si.hStdError = writePipe;
    si.hStdInput = nul != INVALID_HANDLE_VALUE ? nul : GetStdHandle(STD_INPUT_HANDLE);
    PROCESS_INFORMATION pi{};
    std::wstring command = BuildCommand();
    log << "CMD " << Narrow(command) << "\n";
    BOOL ok = CreateProcessW(nullptr, command.data(), nullptr, nullptr, TRUE,
        CREATE_NO_WINDOW, nullptr, g_exeDir.c_str(), &si, &pi);
    CloseHandle(writePipe);
    if (nul != INVALID_HANDLE_VALUE) CloseHandle(nul);
    if (!ok) {
        log << "CreateProcess failed: " << GetLastError() << "\n";
        g_lastError = L"No se pudo iniciar el motor de instalación (more-newsctl.exe).";
        CloseHandle(readPipe);
        PostMessageW(window, WM_APP_DONE, 1, 0);
        return;
    }
    g_child = pi.hProcess;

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
            log << line << "\n";
            if (line.find("\"step\"") == std::string::npos) {
                if (line.rfind("ERROR", 0) == 0) g_lastError = Widen(line);
                if (Interesting(line)) {
                    {
                        std::lock_guard<std::mutex> lock(g_lineMutex);
                        if (g_pending.size() < 300) g_pending.push_back(Widen(line));
                    }
                    PostMessageW(window, WM_APP_LINE, 0, 0);
                }
                continue;
            }
            int step = ParseIntAfter(line, "\"step\":", 0);
            int percent = ParseIntAfter(line, "\"percent\":", 0);
            bool isDone = line.find("\"state\":\"done\"") != std::string::npos;
            if (step >= 1 && step <= g_stepCount) {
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
    g_child = nullptr;
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    PostMessageW(window, WM_APP_DONE, code, 0);
}

void DrawSteps(Graphics& g, int width) {
    const float fontSize = g_uninstall ? 13.0f : 15.0f;
    const float smallSize = g_uninstall ? 11.0f : 13.0f;
    Font font(L"Segoe UI", fontSize, FontStyleRegular, UnitPixel);
    Font smallFont(L"Segoe UI", smallSize, FontStyleRegular, UnitPixel);
    SolidBrush ink(Color(255, 28, 46, 58));
    SolidBrush muted(Color(255, 96, 112, 124));
    SolidBrush accent(Color(255, 42, 150, 148));
    SolidBrush white(Color(255, 255, 255, 255));
    Pen line(Color(255, 190, 214, 216), 1.4f);
    int current = g_current.load();
    const int cols = g_uninstall ? 3 : 2;
    const float colW = g_uninstall ? 262.0f : 400.0f;
    const float rowH = g_uninstall ? 26.0f : 30.0f;
    const float y0 = 300.0f;
    const float size = g_uninstall ? 18.0f : 22.0f;
    const float textGap = g_uninstall ? 26.0f : 32.0f;
    for (int i = 0; i < g_stepCount; ++i) {
        int col = i % cols;
        int row = i / cols;
        float x = 76.0f + col * colW;
        float y = y0 + row * rowH;
        RectF circle(x, y, size, size);
        if (g_done[i]) {
            g.FillEllipse(&accent, circle);
            g.DrawString(L"✓", -1, &smallFont, PointF(x + (g_uninstall ? 3.0f : 4.0f), y + 1), &white);
        } else if (i + 1 == current) {
            g.FillEllipse(&accent, circle);
            g.DrawString(std::to_wstring(i + 1).c_str(), -1, &smallFont,
                PointF(x + (g_uninstall ? 5.0f : 7.0f), y + (g_uninstall ? 1.0f : 2.0f)), &white);
        } else {
            g.DrawEllipse(&line, circle);
            g.DrawString(std::to_wstring(i + 1).c_str(), -1, &smallFont,
                PointF(x + (g_uninstall ? 5.0f : 7.0f), y + (g_uninstall ? 1.0f : 2.0f)), &muted);
        }
        SolidBrush* brush = g_done[i] ? &muted : (i + 1 == current ? &ink : &muted);
        g.DrawString(g_stepLabels[i], -1, &font, PointF(x + textGap, y - 2.0f), brush);
    }
}

void FillRounded(Graphics& g, const RectF& rect, float radius, Brush* brush) {
    GraphicsPath path;
    float d = radius * 2.0f;
    path.AddArc(rect.X, rect.Y, d, d, 180.0f, 90.0f);
    path.AddArc(rect.GetRight() - d, rect.Y, d, d, 270.0f, 90.0f);
    path.AddArc(rect.GetRight() - d, rect.GetBottom() - d, d, d, 0.0f, 90.0f);
    path.AddArc(rect.X, rect.GetBottom() - d, d, d, 90.0f, 90.0f);
    path.CloseFigure();
    g.FillPath(brush, &path);
}

void Paint(HWND window) {
    PAINTSTRUCT ps{};
    HDC dc = BeginPaint(window, &ps);
    RECT client{};
    GetClientRect(window, &client);
    int width = client.right - client.left;
    HDC mem = CreateCompatibleDC(dc);
    HBITMAP bmp = CreateCompatibleBitmap(dc, client.right, client.bottom);
    HGDIOBJ oldBitmap = SelectObject(mem, bmp);
    {
        Graphics g(mem);
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
        // Fondo en capas pastel: azul muy claro arriba, verde suave abajo.
        LinearGradientBrush backdrop(Rect(0, 0, width, client.bottom),
            Color(255, 244, 251, 254), Color(255, 240, 252, 245),
            LinearGradientModeVertical);
        g.FillRectangle(&backdrop, 0, 0, width, client.bottom);
        SolidBrush blueLayer(Color(34, 124, 192, 238));
        g.FillEllipse(&blueLayer, -190, -240, 620, 620);
        SolidBrush greenLayer(Color(30, 128, 212, 174));
        g.FillEllipse(&greenLayer, width - 430, 400, 640, 640);
        SolidBrush mintLayer(Color(24, 172, 232, 210));
        g.FillEllipse(&mintLayer, width - 280, -150, 430, 430);
        SolidBrush skyLayer(Color(20, 156, 208, 244));
        g.FillEllipse(&skyLayer, -140, 380, 430, 430);
        SolidBrush panel(Color(206, 255, 255, 255));
        FillRounded(g, RectF(36.0f, 14.0f, (float)width - 72.0f, 660.0f), 26.0f, &panel);
        Pen edge(Color(90, 196, 222, 230), 1.0f);
        GraphicsPath outline;
        float d = 52.0f;
        RectF r(36.0f, 14.0f, (float)width - 72.0f, 660.0f);
        outline.AddArc(r.X, r.Y, d, d, 180.0f, 90.0f);
        outline.AddArc(r.GetRight() - d, r.Y, d, d, 270.0f, 90.0f);
        outline.AddArc(r.GetRight() - d, r.GetBottom() - d, d, d, 0.0f, 90.0f);
        outline.AddArc(r.X, r.GetBottom() - d, d, d, 90.0f, 90.0f);
        outline.CloseFigure();
        g.DrawPath(&edge, &outline);
        if (g_logo) {
            int size = 180;
            int x = (width - size) / 2;
            g.DrawImage(g_logo, x, 12, size, size);
        }
        Font title(L"Segoe UI", 28, FontStyleBold, UnitPixel);
        Font body(L"Segoe UI", 15, FontStyleRegular, UnitPixel);
        SolidBrush ink(Color(255, 22, 38, 48));
        SolidBrush muted(Color(255, 74, 96, 108));
        StringFormat center;
        center.SetAlignment(StringAlignmentCenter);
        g.DrawString(g_uninstall ? L"Desinstalación de More News" : L"Instalación de More News",
            -1, &title, RectF(0, 198, (float)width, 40), &center, &ink);
        std::wstring intro = g_uninstall
            ? L"Se eliminarán la aplicación, la base de datos, los servicios y la configuración de este equipo. Esta acción no se puede deshacer."
            : L"Bienvenido a la instalación de More News, una aplicación para obtener información del mundo en tu escritorio.";
        RectF introRect(92, 240, (float)width - 184, 56);
        StringFormat left;
        left.SetAlignment(StringAlignmentNear);
        g.DrawString(intro.c_str(), -1, &body, introRect, &left, &muted);
        DrawSteps(g, width);

        // Tarjeta explicativa: qué se está haciendo en este momento.
        Font cardTitleFont(L"Segoe UI", 15, FontStyleBold, UnitPixel);
        Font cardBodyFont(L"Segoe UI", 13, FontStyleRegular, UnitPixel);
        Font cardDetailFont(L"Segoe UI", 12, FontStyleRegular, UnitPixel);
        const float cardY = g_uninstall ? 458.0f : 420.0f;
        SolidBrush cardFill(Color(150, 247, 252, 253));
        FillRounded(g, RectF(76.0f, cardY, (float)width - 152.0f, 130.0f), 14.0f, &cardFill);
        Pen cardEdge(Color(110, 186, 218, 226), 1.0f);
        GraphicsPath border;
        float bd = 28.0f;
        RectF borderRect(76.0f, cardY, (float)width - 152.0f, 130.0f);
        border.AddArc(borderRect.X, borderRect.Y, bd, bd, 180.0f, 90.0f);
        border.AddArc(borderRect.GetRight() - bd, borderRect.Y, bd, bd, 270.0f, 90.0f);
        border.AddArc(borderRect.GetRight() - bd, borderRect.GetBottom() - bd, bd, bd, 0.0f, 90.0f);
        border.AddArc(borderRect.X, borderRect.GetBottom() - bd, bd, bd, 90.0f, 90.0f);
        border.CloseFigure();
        g.DrawPath(&cardEdge, &border);

        std::wstring cardTitle, cardBody, cardDetail;
        if (g_success) {
            cardTitle = g_uninstall ? L"Desinstalación completada" : L"Instalación completada";
            cardBody = g_uninstall
                ? L"More News y todos sus datos se han eliminado de este equipo."
                : L"More News y sus 12 servicios están funcionando. Puedes cerrar esta ventana.";
            cardDetail = g_uninstall
                ? L"Puedes cerrar esta ventana; se cerrará sola en unos segundos."
                : L"Accesos directos creados en el menú Inicio y el escritorio.";
        } else if (g_failed) {
            cardTitle = g_uninstall ? L"La desinstalación no se pudo completar"
                                    : L"La instalación no se pudo completar";
            cardBody = g_lastError.empty()
                ? (g_uninstall ? L"El motor de desinstalación terminó con un error."
                               : L"El motor de instalación terminó con un error.")
                : g_lastError;
            cardDetail = L"Pulsa Reintentar. El registro completo está en setup.log.";
        } else if (g_running && g_current.load() > 0) {
            int step = g_current.load();
            cardTitle = L"Paso " + std::to_wstring(step) + L" de " + std::to_wstring(g_stepCount) + L" · " + g_stepLabels[step - 1];
            cardBody = g_stepDetails[step - 1];
            cardDetail = g_detail.empty() ? L"Trabajando…" : g_detail;
        } else if (g_uninstall) {
            cardTitle = L"Listo para desinstalar";
            cardBody = L"Se detendrán y eliminarán los 12 servicios, la aplicación, la base de datos y los accesos directos.";
            cardDetail = L"Pulsa Desinstalar para comenzar.";
        } else {
            cardTitle = L"Listo para instalar";
            cardBody = L"Se instalará todo desde cero: aplicación, PostgreSQL, base de datos, feeds y 12 servicios. Puede tardar varios minutos.";
            cardDetail = L"Pulsa Instalar para comenzar.";
        }
        if (cardDetail.size() > 118) cardDetail = cardDetail.substr(0, 115) + L"…";
        SolidBrush cardTitleInk(Color(255, 20, 92, 104));
        SolidBrush faint(Color(255, 108, 130, 140));
        g.DrawString(cardTitle.c_str(), -1, &cardTitleFont,
            RectF(94, cardY + 10, (float)width - 188, 22), &left, &cardTitleInk);
        g.DrawString(cardBody.c_str(), -1, &cardBodyFont,
            RectF(94, cardY + 32, (float)width - 188, 50), &left, &muted);
        g.DrawString(cardDetail.c_str(), -1, &cardDetailFont,
            RectF(94, cardY + 84, (float)width - 188, 20), &left, &faint);
    }
    BitBlt(dc, 0, 0, client.right, client.bottom, mem, 0, 0, SRCCOPY);
    SelectObject(mem, oldBitmap);
    DeleteObject(bmp);
    DeleteDC(mem);
    EndPaint(window, &ps);
}

void Layout(HWND window) {
    RECT client{};
    GetClientRect(window, &client);
    int width = client.right;
    int cardY = g_uninstall ? 458 : 420;
    if (g_progress) MoveWindow(g_progress, 76, cardY + 126, width - 152, 18, TRUE);
    if (g_install) MoveWindow(g_install, width - 330, cardY + 158, 190, 34, TRUE);
    if (g_cancel) MoveWindow(g_cancel, width - 130, cardY + 158, 100, 34, TRUE);
}

LRESULT CALLBACK WndProc(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    switch (message) {
    case WM_CREATE:
        g_window = window;
        g_progress = CreateWindowExW(0, PROGRESS_CLASSW, nullptr,
            WS_CHILD | WS_VISIBLE | PBS_SMOOTH, 0, 0, 0, 0, window, nullptr, g_instance, nullptr);
        g_install = CreateWindowExW(0, L"BUTTON", g_uninstall ? L"Desinstalar" : L"Instalar",
            WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON | BS_DEFPUSHBUTTON, 0, 0, 0, 0,
            window, (HMENU)1, g_instance, nullptr);
        g_cancel = CreateWindowExW(0, L"BUTTON", L"Cancelar",
            WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON, 0, 0, 0, 0, window, (HMENU)2, g_instance, nullptr);
        SendMessageW(g_progress, PBM_SETRANGE, 0, MAKELPARAM(0, 100));
        SendMessageW(g_progress, PBM_SETPOS, 0, 0);
        SendMessageW(g_progress, PBM_SETBKCOLOR, 0, RGB(226, 242, 248));
        SendMessageW(g_progress, PBM_SETBARCOLOR, 0, RGB(150, 214, 190));
        SetTimer(window, 1, 400, nullptr);
        Layout(window);
        return 0;
    case WM_SIZE:
        Layout(window);
        return 0;
    case WM_ERASEBKGND:
        return 1;
    case WM_TIMER:
        if (wParam == 1) PumpDetail(window);
        else if (wParam == 2) DestroyWindow(window);
        return 0;
    case WM_APP_LINE:
        PumpDetail(window);
        return 0;
    case WM_PAINT:
        Paint(window);
        return 0;
    case WM_COMMAND:
        if (LOWORD(wParam) == 1 && !g_running) {
            if (!g_uninstall && g_online.empty()) {
                std::wstring server = g_payload + L"\\bin\\server.exe";
                if (GetFileAttributesW(server.c_str()) == INVALID_FILE_ATTRIBUTES) {
                    std::wstring msg = L"No se encuentra el payload de More News en:\n\n" + g_payload +
                        L"\n\nComprueba que la carpeta contiene bin, pgsql, ai y database.";
                    MessageBoxW(window, msg.c_str(), L"More News", MB_OK | MB_ICONERROR);
                    return 0;
                }
            }
            SetWindowTextW(g_install, g_uninstall ? L"Desinstalando…" : L"Instalando…");
            for (int i = 0; i < g_stepCount; ++i) g_done[i] = false;
            g_success = false;
            g_failed = false;
            g_lastError.clear();
            g_detail.clear();
            {
                std::lock_guard<std::mutex> lock(g_lineMutex);
                g_pending.clear();
            }
            g_lastLineTick = 0;
            g_current = 0;
            g_percent = 0;
            g_running = true;
            SendMessageW(g_progress, PBM_SETPOS, 0, 0);
            InvalidateRect(window, nullptr, FALSE);
            std::thread(InstallThread, window).detach();
        } else if (LOWORD(wParam) == 2) {
            if (g_running) {
                if (MessageBoxW(window, L"La instalación está en curso. ¿Detenerla?",
                        L"More News", MB_YESNO | MB_ICONQUESTION) == IDYES) {
                    HANDLE child = g_child.load();
                    if (child) TerminateProcess(child, 1);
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
        if (done && step >= 1 && step <= g_stepCount) g_done[step - 1] = true;
        int percent = (int)lParam;
        if (percent < 0) percent = 0;
        if (percent > 100) percent = 100;
        if (percent == 0) percent = (step - 1) * 100 / g_stepCount;
        g_percent = percent;
        SendMessageW(g_progress, PBM_SETPOS, percent, 0);
        InvalidateRect(window, nullptr, FALSE);
        return 0;
    }
    case WM_APP_DONE: {
        int code = (int)wParam;
        g_running = false;
        EnableWindow(g_install, TRUE);
        EnableWindow(g_cancel, TRUE);
        if (code == 0) {
            g_success = true;
            g_failed = false;
            g_detail = g_uninstall
                ? L"More News y todos sus datos se han eliminado."
                : L"Accesos directos creados en el menú Inicio y el escritorio.";
            for (int i = 0; i < g_stepCount; ++i) g_done[i] = true;
            g_current = g_stepCount;
            SendMessageW(g_progress, PBM_SETPOS, 100, 0);
            if (!g_uninstall) {
                CreateShortcutsAndRegistry();
            } else {
                // Desinstalado desde Configuración: cerrar solo al terminar.
                SetTimer(window, 2, 4000, nullptr);
            }
            SetWindowTextW(g_install, L"Cerrar");
            SetWindowLongPtrW(g_install, GWLP_ID, 3);
        } else {
            g_failed = true;
            std::wstring detail = g_lastError.empty()
                ? (g_uninstall ? L"El motor de desinstalación terminó con un error."
                               : L"El motor de instalación terminó con un error.")
                : g_lastError;
            std::wstring msg = (g_uninstall ? L"La desinstalación no se pudo completar.\n\n"
                                            : L"La instalación no se pudo completar.\n\n") + detail +
                L"\n\nEl registro completo está en:\n" + g_exeDir + L"\\setup.log";
            MessageBoxW(window, msg.c_str(), L"More News", MB_OK | MB_ICONERROR);
            SetWindowTextW(g_install, L"Reintentar");
        }
        InvalidateRect(window, nullptr, FALSE);
        return 0;
    }
    case WM_DESTROY: {
        if (g_uninstall) {
            // El desinstalador temporal se borra al salir (solo si vive en %TEMP%).
            wchar_t self[MAX_PATH]{};
            GetModuleFileNameW(nullptr, self, MAX_PATH);
            wchar_t tempDir[MAX_PATH]{};
            GetTempPathW(MAX_PATH, tempDir);
            std::wstring selfPath = self;
            if (_wcsnicmp(self, tempDir, wcslen(tempDir)) == 0) {
                std::wstring cmd = L"cmd.exe /c ping -n 3 127.0.0.1 >nul & del /f /q \"" + selfPath + L"\"";
                STARTUPINFOW si{};
                si.cb = sizeof(si);
                si.dwFlags = STARTF_USESHOWWINDOW;
                si.wShowWindow = SW_HIDE;
                PROCESS_INFORMATION pi{};
                if (CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, FALSE,
                        CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
                    CloseHandle(pi.hThread);
                    CloseHandle(pi.hProcess);
                }
            }
        }
        if (!g_toolsDir.empty()) {
            // El logo sigue abierto por GDI+ hasta que el proceso termina:
            // se borra desde un cmd oculto unos segundos después.
            std::wstring cmd = L"cmd.exe /c ping -n 3 127.0.0.1 >nul & rmdir /s /q \"" + g_toolsDir + L"\"";
            STARTUPINFOW si{};
            si.cb = sizeof(si);
            si.dwFlags = STARTF_USESHOWWINDOW;
            si.wShowWindow = SW_HIDE;
            PROCESS_INFORMATION pi{};
            if (CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, FALSE,
                    CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
                CloseHandle(pi.hThread);
                CloseHandle(pi.hProcess);
            }
        }
        PostQuitMessage(0);
        return 0;
    }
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

    // Instalador de un solo fichero: extrae el motor y el logo embebidos.
    wchar_t tempPath[MAX_PATH]{};
    GetTempPathW(MAX_PATH, tempPath);
    g_toolsDir = std::wstring(tempPath) + L"more-news-setup-" + std::to_wstring(GetCurrentProcessId());
    CreateDirectoryW(g_toolsDir.c_str(), nullptr);
    const std::wstring embeddedCtl = g_toolsDir + L"\\more-newsctl.exe";
    const std::wstring embeddedLogo = g_toolsDir + L"\\more-news-logo.png";
    const bool haveCtl = ExtractResource(instance, 2, embeddedCtl);
    const bool haveLogo = ExtractResource(instance, 3, embeddedLogo);
    g_ctlPath = haveCtl ? embeddedCtl : g_exeDir + L"\\more-newsctl.exe";

    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (argv) {
        for (int i = 1; i < argc; ++i) {
            std::wstring_view arg = argv[i];
            if (arg == L"--payload" && i + 1 < argc) g_payload = argv[++i];
            else if (arg == L"--app-dir" && i + 1 < argc) g_appDir = argv[++i];
            else if (arg == L"--data-dir" && i + 1 < argc) g_dataDir = argv[++i];
            else if (arg == L"--auto") g_auto = true;
            else if (arg == L"--uninstall") g_uninstall = true;
            else if (arg == L"--online" && i + 1 < argc) g_online = argv[++i];
        }
        LocalFree(argv);
    }

    if (g_uninstall) {
        g_stepLabels = kUninstallLabels;
        g_stepDetails = kUninstallDetails;
        g_stepCount = 16;
        // Si se ejecuta desde la propia instalación, no puede borrar su
        // ejecutable: se copia a %TEMP% y continúa desde allí.
        wchar_t self[MAX_PATH]{};
        GetModuleFileNameW(nullptr, self, MAX_PATH);
        std::wstring prefix = g_appDir + L"\\";
        if (_wcsnicmp(self, prefix.c_str(), prefix.size()) == 0) {
            wchar_t tempDir[MAX_PATH]{};
            GetTempPathW(MAX_PATH, tempDir);
            std::wstring temp = std::wstring(tempDir) + L"more-news-uninstall-" +
                std::to_wstring(GetCurrentProcessId()) + L".exe";
            if (CopyFileW(self, temp.c_str(), FALSE)) {
                std::wstring tempLogo = std::wstring(tempDir) + L"more-news-logo.png";
                CopyFileW((g_appDir + L"\\more-news-logo.png").c_str(), tempLogo.c_str(), FALSE);
                std::wstring args = L"\"" + temp + L"\" --uninstall --auto --app-dir \"" + g_appDir + L"\"";
                STARTUPINFOW si{};
                si.cb = sizeof(si);
                PROCESS_INFORMATION pi{};
                if (CreateProcessW(nullptr, args.data(), nullptr, nullptr, FALSE, 0,
                        nullptr, nullptr, &si, &pi)) {
                    CloseHandle(pi.hThread);
                    CloseHandle(pi.hProcess);
                    return 0;
                }
            }
        }
    }

    if (!g_uninstall && g_online.empty()) {
        std::wstring server = g_payload + L"\\bin\\server.exe";
        if (GetFileAttributesW(server.c_str()) == INVALID_FILE_ATTRIBUTES) {
            g_online = kDefaultOnline;
        }
    }

    std::wstring logoPath = haveLogo ? embeddedLogo : g_exeDir + L"\\more-news-logo.png";
    g_logo = Image::FromFile(logoPath.c_str());
    if (!g_logo || g_logo->GetLastStatus() != Ok) {
        delete g_logo;
        g_logo = nullptr;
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

    HWND window = CreateWindowExW(0, kClassName,
        g_uninstall ? L"Desinstalación de More News" : L"Instalación de More News",
        WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX | WS_CLIPCHILDREN,
        CW_USEDEFAULT, CW_USEDEFAULT, 900, 724, nullptr, nullptr, instance, nullptr);
    if (!window) return 1;
    ShowWindow(window, show);
    UpdateWindow(window);
    // Un solo ejecutable: al abrirlo desinstala lo anterior y reinstala solo.
    // El desinstalador de Windows pasa --auto; en instalación se arranca siempre.
    if (g_auto || !g_uninstall) PostMessageW(window, WM_COMMAND, 1, 0);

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

/// Win32 dark-mode helper - pure WinAPI, no VCL/LCL dependency (unit-testable).
// The uxtheme.dll dark-mode entry points are undocumented ordinal exports:
//   https://gist.github.com/rounk-ctrl/b04e5622e30e0d62956870d5c22b7017
//   https://github.com/ysc3839/win32-darkmode
//   https://stackoverflow.com/a/62811758 (dark title bar attribute)
// They are resolved dynamically with build-number guards: a static
// `external 'uxtheme.dll' index N` import would abort process load on any
// Windows where the ordinal is absent, and ordinal 135 even changed meaning
// between builds (AllowDarkModeForApp on 1809, SetPreferredAppMode on 1903+).
unit ui.theme.native;

// Dwmapi arrived with the Vista-era RTL: Delphi 7 (and FPC) have no such unit,
// so there the one entry point used below is bound from dwmapi.dll by hand.
{$ifdef FPC}
  // no Dwmapi unit
{$else}
  {$ifdef CONDITIONALEXPRESSIONS} // Delphi 6+
    {$if CompilerVersion >= 18.5} // Delphi 2007 was the first to ship Dwmapi
      {$define HASDWMAPIUNIT}
    {$ifend}
  {$endif}
{$endif}

interface

uses
  Windows,
  SysUtils,
  UxTheme
  {$ifdef HASDWMAPIUNIT}
  , Dwmapi
  {$endif}
  ;

type
  /// argument of uxtheme SetPreferredAppMode (ordinal 135 on build 18362+)
  TPreferredAppMode = (dmDefault, dmAllowDark, dmForceDark, dmForceLight, dmMax);

/// true Windows build number via ntdll RtlGetVersion
// - GetVersionEx (Win32BuildNumber) lies without a supportedOS manifest,
//   which would silently disable dark mode in unmanifested builds
function WindowsBuildNumber: DWORD;

/// true when this Windows build exports the dark-mode ordinals (10 1809+)
function DarkModeApiAvailable: Boolean;

/// system-wide "apps should use dark mode" flag (false when unsupported)
function SystemUsesDarkMode: Boolean;

/// map a Win32/VCL window class name to its dark theme sub-app name
// - pure function (no HWND), so it is testable headlessly
// - VCL subclasses the common controls under its own class names ('TButton'
//   over BUTTON, 'TEdit' over EDIT...), hence the substring matching
// - returns false (and ThemeClass='') when the class has no known dark variant
function DarkThemeClassFor(const Win32ClassName: string;
  out ThemeClass: string): Boolean;

/// apply (or remove) the dark theme sub-app names on Root and every descendant
// - controls created after this call are NOT themed: call it again (VCL
//   RecreateWnd also drops the theme, e.g. after BorderStyle changes)
procedure ApplyDarkThemeToWindowTree(Root: HWND; Enable: Boolean);

/// dark title bar via DWMWA_USE_IMMERSIVE_DARK_MODE (19 before 20H1, 20 after)
procedure UseImmersiveDarkMode(Handle: HWND; Enable: Boolean);

/// opt-in Windows 11 small rounded corners (no-op before build 22000)
procedure EnableNCShadow(Wnd: HWND);

/// one-call setup: app dark mode, dark title bar, dark menus, child controls
// - safe no-op on Windows without dark-mode support
procedure SetDarkMode(Handle: HWND; Enable: Boolean);

implementation

const
  WM_THEMECHANGED = $031A;
  LOAD_LIBRARY_SEARCH_SYSTEM32 = $00000800;

type
  // RTL_OSVERSIONINFOW - own declaration to stay Delphi/FPC neutral
  TRtlOsVersionInfoW = record
    dwOSVersionInfoSize: DWORD;
    dwMajorVersion: DWORD;
    dwMinorVersion: DWORD;
    dwBuildNumber: DWORD;
    dwPlatformId: DWORD;
    szCSDVersion: array[0..127] of WideChar;
  end;

// exported by name from every supported ntdll: safe as a static import
function RtlGetVersion(var Info: TRtlOsVersionInfoW): LongInt; stdcall;
  external 'ntdll.dll' name 'RtlGetVersion';

type
  // the ordinals return/take C++ bool (1 byte) -> ByteBool, never 4-byte BOOL
  TAllowDarkModeForWindow = function(hWnd: HWND; Allow: ByteBool): ByteBool; stdcall;
  TSetPreferredAppMode = function(Mode: integer): integer; stdcall;
  TAllowDarkModeForApp = function(Allow: ByteBool): ByteBool; stdcall;
  TShouldAppsUseDarkMode = function: ByteBool; stdcall;
  TSimpleProc = procedure; stdcall;
  TAllowDarkModeForWindowWithParentFallback =
    function(hWnd: HWND; AutoThemeChange: ByteBool): ByteBool; stdcall;

var
  uxLoaded: Boolean;
  uxRefreshImmersiveColorPolicyState: TSimpleProc;                // ordinal 104
  uxShouldAppsUseDarkMode: TShouldAppsUseDarkMode;                // ordinal 132
  uxAllowDarkModeForWindow: TAllowDarkModeForWindow;              // ordinal 133
  uxSetPreferredAppMode: TSetPreferredAppMode;                    // ordinal 135 (18362+)
  uxAllowDarkModeForApp: TAllowDarkModeForApp;                    // ordinal 135 (17763..18361)
  uxFlushMenuThemes: TSimpleProc;                                 // ordinal 136
  uxAllowDarkModeForWindowWithParentFallback:
    TAllowDarkModeForWindowWithParentFallback;                    // ordinal 145 (Win11)

{$ifndef HASDWMAPIUNIT}

// Stand-in for the Dwmapi unit on compilers that predate it. Bound late on
// purpose: dwmapi.dll does not exist before Vista, and a static import would
// abort process load there instead of just doing nothing.
type
  TDwmSetWindowAttributeApi = function(Wnd: HWND; Attribute: DWORD;
    Value: Pointer; ValueSize: DWORD): HRESULT; stdcall;

var
  dwmSetAttr: TDwmSetWindowAttributeApi;
  dwmChecked: Boolean;

function DwmSetWindowAttribute(Wnd: HWND; Attribute: DWORD;
  Value: Pointer; ValueSize: DWORD): HRESULT;
var
  h: HMODULE;
begin
  if not dwmChecked then
  begin
    dwmChecked := true;
    h := LoadLibrary('dwmapi.dll');
    if h <> 0 then
      dwmSetAttr :=
        TDwmSetWindowAttributeApi(GetProcAddress(h, 'DwmSetWindowAttribute'));
  end;
  if Assigned(dwmSetAttr) then
    result := dwmSetAttr(Wnd, Attribute, Value, ValueSize)
  else
    result := HRESULT($80004001); // E_NOTIMPL
end;

{$endif}

function WindowsBuildNumber: DWORD;
var
  info: TRtlOsVersionInfoW;
begin
  FillChar(info, SizeOf(info), 0); // Default(T) is Delphi 2009+
  info.dwOSVersionInfoSize := SizeOf(info);
  if RtlGetVersion(info) = 0 then
    result := info.dwBuildNumber
  else
    result := DWORD(Win32BuildNumber); // unreachable in practice
end;

procedure InitDarkModeApis;
var
  h: HMODULE;
  build: DWORD;
begin
  if uxLoaded then
    exit;
  uxLoaded := true;
  build := WindowsBuildNumber;
  if build < 17763 then // dark-mode ordinals appeared in 10 1809
    exit;
  h := LoadLibraryEx('uxtheme.dll', 0, LOAD_LIBRARY_SEARCH_SYSTEM32);
  if h = 0 then
    exit; // keep the module loaded for process lifetime (never FreeLibrary)
  uxRefreshImmersiveColorPolicyState :=
    TSimpleProc(GetProcAddress(h, PAnsiChar(104)));
  uxShouldAppsUseDarkMode :=
    TShouldAppsUseDarkMode(GetProcAddress(h, PAnsiChar(132)));
  uxAllowDarkModeForWindow :=
    TAllowDarkModeForWindow(GetProcAddress(h, PAnsiChar(133)));
  uxFlushMenuThemes :=
    TSimpleProc(GetProcAddress(h, PAnsiChar(136)));
  // ordinal 135 changed meaning in 1903
  if build >= 18362 then
    uxSetPreferredAppMode :=
      TSetPreferredAppMode(GetProcAddress(h, PAnsiChar(135)))
  else
    uxAllowDarkModeForApp :=
      TAllowDarkModeForApp(GetProcAddress(h, PAnsiChar(135)));
  if build >= 22621 then // recent Windows 11 only
    uxAllowDarkModeForWindowWithParentFallback :=
      TAllowDarkModeForWindowWithParentFallback(GetProcAddress(h, PAnsiChar(145)));
end;

function DarkModeApiAvailable: Boolean;
begin
  InitDarkModeApis;
  result := Assigned(uxAllowDarkModeForWindow);
end;

function SystemUsesDarkMode: Boolean;
begin
  InitDarkModeApis;
  result := Assigned(uxShouldAppsUseDarkMode) and uxShouldAppsUseDarkMode();
end;

function DarkThemeClassFor(const Win32ClassName: string;
  out ThemeClass: string): Boolean;
var
  u: string;
begin
  ThemeClass := '';
  u := UpperCase(Win32ClassName);
  if Pos('RICHEDIT', u) > 0 then
    // DarkMode_Explorer gives dark scrollbars; DarkMode_CFD would restyle
    // the text area and fight the RTF character colors
    ThemeClass := 'DarkMode_Explorer'
  else if (Pos('COMBOBOX', u) > 0) or (Pos('EDIT', u) > 0) or
          (Pos('MEMO', u) > 0) or (Pos('DATETIMEPICK', u) > 0) then
    ThemeClass := 'DarkMode_CFD' // dark border, focus ring and drop-down
  else if Pos('GRID', u) > 0 then
    // VCL grids (TStringGrid...) paint their own cells; the theme only
    // needs to darken their window scrollbars
    ThemeClass := 'DarkMode_Explorer'
  else if (Pos('BUTTON', u) > 0) or (Pos('CHECKBOX', u) > 0) or
          (Pos('RADIO', u) > 0) or (Pos('GROUPBOX', u) > 0) or
          (Pos('LISTVIEW', u) > 0) or (Pos('TREEVIEW', u) > 0) or
          (Pos('LISTBOX', u) > 0) or (Pos('SCROLLBAR', u) > 0) then
    ThemeClass := 'DarkMode_Explorer'
  else if Pos('UPDOWN', u) > 0 then
    ThemeClass := 'DarkMode_Explorer'
  else if Pos('SYSHEADER', u) > 0 then
    ThemeClass := 'ItemsView'; // list-view column header
  result := ThemeClass <> '';
end;

function ApplyThemeEnumProc(h: HWND; lp: LPARAM): BOOL; stdcall;
var
  buf: array[0..63] of WideChar;
  cls, theme: string;
  wide: WideString; // UnicodeString is Delphi 2009+; WideString works on both
begin
  result := true; // continue enumeration whatever happens on this window
  if Assigned(uxAllowDarkModeForWindow) then
    uxAllowDarkModeForWindow(h, lp <> 0);
  if GetClassNameW(h, buf, Length(buf)) = 0 then
    exit;
  wide := PWideChar(@buf); // via WideString: a direct string() cast of a
  cls := wide;             // PWideChar is not portable to an ANSI compiler
  if lp <> 0 then
  begin
    if DarkThemeClassFor(cls, theme) then
    begin
      wide := theme; // a named local keeps the buffer alive across the call
      SetWindowTheme(h, PWideChar(wide), nil);
    end;
  end
  else
    SetWindowTheme(h, nil, nil); // back to the class default theme
  SendMessage(h, WM_THEMECHANGED, 0, 0);
end;

procedure ApplyDarkThemeToWindowTree(Root: HWND; Enable: Boolean);
begin
  InitDarkModeApis;
  if Root = 0 then
    exit;
  ApplyThemeEnumProc(Root, LPARAM(ord(Enable)));
  EnumChildWindows(Root, @ApplyThemeEnumProc, LPARAM(ord(Enable)));
end;

procedure UseImmersiveDarkMode(Handle: HWND; Enable: Boolean);
const
  DWMWA_USE_IMMERSIVE_DARK_MODE_BEFORE_20H1 = 19;
  DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
var
  value, attr: DWORD;
begin
  if WindowsBuildNumber < 17763 then
    exit;
  if Enable then
    value := 1
  else
    value := 0;
  if WindowsBuildNumber >= 18985 then
    attr := DWMWA_USE_IMMERSIVE_DARK_MODE
  else
    attr := DWMWA_USE_IMMERSIVE_DARK_MODE_BEFORE_20H1;
  DwmSetWindowAttribute(Handle, attr, @value, SizeOf(value));
  // repaint the frame so the new caption color shows immediately
  SetWindowPos(Handle, 0, 0, 0, 0, 0,
    SWP_DRAWFRAME or SWP_NOACTIVATE or SWP_NOMOVE or SWP_NOSIZE or SWP_NOZORDER);
end;

procedure EnableNCShadow(Wnd: HWND);
const
  DWMWA_WINDOW_CORNER_PREFERENCE = 33;
  DWMWCP_ROUNDSMALL = 3;
var
  pref: DWORD;
begin
  if WindowsBuildNumber < 22000 then
    exit; // the corner-preference attribute exists on Windows 11 only
  pref := DWMWCP_ROUNDSMALL;
  DwmSetWindowAttribute(Wnd, DWMWA_WINDOW_CORNER_PREFERENCE, @pref, SizeOf(pref));
end;

procedure SetDarkMode(Handle: HWND; Enable: Boolean);
begin
  InitDarkModeApis;
  UseImmersiveDarkMode(Handle, Enable); // title bar works even w/o the ordinals
  if not DarkModeApiAvailable then
    exit;
  // app-level mode: dark context menus + dark-aware common controls
  // (forced, not dmAllowDark: this app paints a dark palette unconditionally)
  if Assigned(uxSetPreferredAppMode) then
  begin
    if Enable then
      uxSetPreferredAppMode(ord(dmForceDark))
    else
      uxSetPreferredAppMode(ord(dmDefault));
  end
  else if Assigned(uxAllowDarkModeForApp) then
    uxAllowDarkModeForApp(Enable);
  if Assigned(uxAllowDarkModeForWindow) then
    uxAllowDarkModeForWindow(Handle, Enable);
  if Assigned(uxRefreshImmersiveColorPolicyState) then
    uxRefreshImmersiveColorPolicyState;
  if Assigned(uxFlushMenuThemes) then
    uxFlushMenuThemes;
  if Assigned(uxAllowDarkModeForWindowWithParentFallback) then
    // Win11: children of Handle pick dark variants automatically
    uxAllowDarkModeForWindowWithParentFallback(Handle, true);
  // children created later are covered by TMainForm.DoShow re-applying this
  ApplyDarkThemeToWindowTree(Handle, Enable);
end;

end.

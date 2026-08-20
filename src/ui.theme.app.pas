/// application-wide theme state: Auto / Dark / Light, plus themed dialogs.
// ui.theme.manager themes ONE form. An application also has secondary forms
// and the VCL's own message dialogs, and all of them have to agree on which
// theme is currently in force - otherwise the main window goes dark and every
// dialog it opens flashes up white.
//
// This unit holds that single answer (the mode, resolved against the Windows
// setting when it is tmAuto) and offers one call per secondary window.
//
// Message dialogs are handled by building them with CreateMessageDialog and
// theming them before ShowModal, rather than by hooking Screen or Application
// globally: it is explicit, it cannot fire at surprising moments, and it needs
// nothing newer than Delphi 7.
unit ui.theme.app;

interface

uses
  Windows,
  SysUtils,
  Classes,
  Controls,
  Forms,
  Dialogs,
  ui.theme.palette,
  ui.theme.native,
  ui.theme.vcl;

type
  /// how the application picks its theme
  // - tmAuto follows the Windows "choose your default app mode" setting
  TThemeMode = (tmAuto, tmDark, tmLight);

/// parse a config value; anything unrecognised falls back to tmAuto
function ThemeModeFromString(const Value: string): TThemeMode;

/// the config spelling of a mode: 'Auto', 'Dark' or 'Light'
function ThemeModeToString(Mode: TThemeMode): string;

/// change the application-wide mode (does not repaint anything by itself)
procedure SetAppThemeMode(Mode: TThemeMode);

/// the mode as configured, before resolving tmAuto
function AppThemeMode: TThemeMode;

/// the mode as it actually applies right now, with tmAuto resolved
function AppThemeIsDark: Boolean;

/// the palette matching AppThemeIsDark
function AppPalette: TDarkPalette;

/// the next mode in the Auto -> Dark -> Light -> Auto cycle
function NextThemeMode(Mode: TThemeMode): TThemeMode;

/// a caption for a theme toggle button, e.g. 'Theme : Auto (sombre)'
function ThemeButtonCaption: string;

/// apply the current application theme to a secondary or modal form
// - one call, from the form's OnCreate (or just before ShowModal)
procedure ThemeSecondaryForm(Form: TCustomForm);

/// MessageDlg that obeys the application theme
function ThemedMessageDlg(const Msg: string; DlgType: TMsgDlgType;
  Buttons: TMsgDlgButtons; HelpCtx: Longint): Integer;

/// ShowMessage that obeys the application theme
procedure ThemedShowMessage(const Msg: string);

/// an error box that obeys the application theme
procedure ThemedErrorBox(const Msg, Title: string);

implementation

var
  fMode: TThemeMode;

function ThemeModeFromString(const Value: string): TThemeMode;
var
  v: string;
begin
  v := UpperCase(Trim(Value));
  if v = 'DARK' then
    result := tmDark
  else if v = 'LIGHT' then
    result := tmLight
  else
    result := tmAuto;
end;

function ThemeModeToString(Mode: TThemeMode): string;
begin
  case Mode of
    tmDark:  result := 'Dark';
    tmLight: result := 'Light';
  else
    result := 'Auto';
  end;
end;

procedure SetAppThemeMode(Mode: TThemeMode);
begin
  fMode := Mode;
end;

function AppThemeMode: TThemeMode;
begin
  result := fMode;
end;

function AppThemeIsDark: Boolean;
begin
  case fMode of
    tmDark:  result := True;
    tmLight: result := False;
  else
    // tmAuto: follow Windows, and stay light where the flag is unsupported
    result := SystemUsesDarkMode;
  end;
end;

function AppPalette: TDarkPalette;
begin
  result := DefaultPalette(AppThemeIsDark);
end;

function NextThemeMode(Mode: TThemeMode): TThemeMode;
begin
  case Mode of
    tmAuto:  result := tmDark;
    tmDark:  result := tmLight;
  else
    result := tmAuto;
  end;
end;

function ThemeButtonCaption: string;
var
  suffix: string;
begin
  case fMode of
    tmDark:  result := 'Theme : sombre';
    tmLight: result := 'Theme : clair';
  else
    begin
      if AppThemeIsDark then
        suffix := 'sombre'
      else
        suffix := 'clair';
      result := 'Theme : auto (' + suffix + ')';
    end;
  end;
end;

procedure ThemeSecondaryForm(Form: TCustomForm);
var
  Pal: TDarkPalette;
  Dark: Boolean;
begin
  if Form = nil then
    exit;
  Dark := AppThemeIsDark;
  Pal := DefaultPalette(Dark);
  ThemeControlTree(Form, Pal, Dark);
  // child HWNDs must exist before the Win32 theme can be pinned on them
  EnsureChildHandles(Form);
  SetDarkMode(Form.Handle, Dark);
end;

function ThemedMessageDlg(const Msg: string; DlgType: TMsgDlgType;
  Buttons: TMsgDlgButtons; HelpCtx: Longint): Integer;
var
  Dlg: TForm;
begin
  Dlg := CreateMessageDialog(Msg, DlgType, Buttons);
  try
    Dlg.HelpContext := HelpCtx;
    Dlg.Position := poMainFormCenter;
    ThemeSecondaryForm(Dlg);
    result := Dlg.ShowModal;
  finally
    Dlg.Free;
  end;
end;

procedure ThemedShowMessage(const Msg: string);
begin
  ThemedMessageDlg(Msg, mtInformation, [mbOK], 0);
end;

procedure ThemedErrorBox(const Msg, Title: string);
var
  Dlg: TForm;
begin
  Dlg := CreateMessageDialog(Msg, mtError, [mbOK]);
  try
    if Title <> '' then
      Dlg.Caption := Title;
    Dlg.Position := poMainFormCenter;
    ThemeSecondaryForm(Dlg);
    Dlg.ShowModal;
  finally
    Dlg.Free;
  end;
end;

initialization
  fMode := tmAuto;

end.

/// dark in-window menu bar for VCL forms.
// Windows' undocumented dark mode (see ui.theme.native) themes POPUP menus via
// SetPreferredAppMode + FlushMenuThemes, but the in-window menu BAR always
// stays light. The bar is painted through the undocumented WM_UAH* messages:
// intercept them and draw the band + items with the palette colors - the same
// approach as Notepad++ and ysc3839/win32-darkmode.
unit ui.theme.menubar;

interface

uses
  Types,
  Windows,
  Messages,
  Classes,
  Graphics,
  Controls,
  Forms;

type
  /// subclasses one form to owner-draw its menu bar when active
  // - create after the form's menu is assigned, free before the form dies
  TDarkMenuBar = class
  private
    fForm: TCustomForm;
    fOldProc: TWndMethod;
    fActive: boolean;
    fBarColor, fTextColor, fHotColor: TColor;
    procedure HookProc(var Msg: TMessage);
    procedure DrawBarBackground(lp: LPARAM);
    procedure DrawBarItem(lp: LPARAM);
    procedure DrawBottomLine;
  public
    constructor Create(aForm: TCustomForm);
    destructor Destroy; override;
    /// switch dark drawing on/off, set the colors, then repaint the bar
    procedure Update(aActive: boolean; aBar, aText, aHot: TColor);
  end;

implementation

const
  WM_UAHDRAWMENU     = $0091; // lParam: PUAHMenu - draw the bar background
  WM_UAHDRAWMENUITEM = $0092; // lParam: PUAHDrawMenuItem - draw one caption
  // WinUser.h owner-draw states missing from the Delphi/FPC Windows unit
  ODS_HOTLIGHT_      = $0040;
  ODS_NOACCEL_       = $0100;

type
  TUAHMenu = record
    hMenu: HMENU;
    hdc: HDC;
    dwFlags: DWORD;
  end;
  PUAHMenu = ^TUAHMenu;

  TUAHMenuItemMetrics = record
    rgSize: array[0..3] of record
      cx, cy: DWORD;
    end; // a C union of bar[2]/popup[4] sizes - not used here
  end;

  TUAHMenuPopupMetrics = record
    rgCx: array[0..3] of DWORD;
    fUpdateMaxWidths: DWORD; // :2 bitfield in C
  end;

  TUAHMenuItem = record
    iPosition: integer;
    umim: TUAHMenuItemMetrics;
    umpm: TUAHMenuPopupMetrics;
  end;

  TUAHDrawMenuItem = record
    dis: TDrawItemStruct;
    um: TUAHMenu;
    umi: TUAHMenuItem;
  end;
  PUAHDrawMenuItem = ^TUAHDrawMenuItem;

  // own MENUBARINFO declaration to stay Delphi/FPC neutral
  TMenuBarInfoRec = record
    cbSize: DWORD;
    rcBar: TRect;
    hMenu: HMENU;
    hwndMenu: HWND;
    flags: DWORD; // fBarFocused:1 + fFocused:1 bitfields
  end;

const
  OBJID_MENU = LONG(-3);

function GetMenuBarInfoApi(hwnd: HWND; idObject, idItem: LONG;
  var mbi: TMenuBarInfoRec): BOOL; stdcall;
  external user32 name 'GetMenuBarInfo';

{ TDarkMenuBar }

constructor TDarkMenuBar.Create(aForm: TCustomForm);
begin
  fForm := aForm;
  fOldProc := fForm.WindowProc;
  fForm.WindowProc := HookProc;
end;

destructor TDarkMenuBar.Destroy;
begin
  if fForm <> nil then
    fForm.WindowProc := fOldProc;
  inherited Destroy;
end;

procedure TDarkMenuBar.Update(aActive: boolean; aBar, aText, aHot: TColor);
begin
  fActive := aActive;
  fBarColor := aBar;
  fTextColor := aText;
  fHotColor := aHot;
  if fForm.HandleAllocated then
    DrawMenuBar(fForm.Handle);
end;

procedure TDarkMenuBar.HookProc(var Msg: TMessage);
begin
  if fActive then
    case Msg.Msg of
      WM_UAHDRAWMENU:
        begin
          DrawBarBackground(Msg.LParam);
          Msg.Result := 1;
          exit;
        end;
      WM_UAHDRAWMENUITEM:
        begin
          DrawBarItem(Msg.LParam);
          Msg.Result := 1;
          exit;
        end;
    end;
  fOldProc(Msg);
  // the frame painters leave a 1px light line under the bar: paint over it
  if fActive and ((Msg.Msg = WM_NCPAINT) or (Msg.Msg = WM_NCACTIVATE)) then
    DrawBottomLine;
end;

procedure TDarkMenuBar.DrawBarBackground(lp: LPARAM);
var
  um: PUAHMenu;
  mbi: TMenuBarInfoRec;
  rw: TRect;
  br: HBRUSH;
begin
  um := PUAHMenu(lp);
  FillChar(mbi, SizeOf(mbi), 0); // Default(T) is Delphi 2009+
  mbi.cbSize := SizeOf(mbi);
  if not GetMenuBarInfoApi(fForm.Handle, OBJID_MENU, 0, mbi) then
    exit;
  GetWindowRect(fForm.Handle, rw);
  OffsetRect(mbi.rcBar, -rw.Left, -rw.Top); // screen -> window coords
  br := CreateSolidBrush(ColorToRGB(fBarColor));
  FillRect(um.hdc, mbi.rcBar, br);
  DeleteObject(br);
end;

procedure TDarkMenuBar.DrawBarItem(lp: LPARAM);
var
  p: PUAHDrawMenuItem;
  // explicitly the W record/API: on an ANSI compiler the unsuffixed names are
  // the A variants, which would read ANSI bytes into the WideChar buffer below
  mii: TMenuItemInfoW;
  buf: array[0..255] of WideChar;
  r: TRect;
  bg: TColor;
  br: HBRUSH;
  flags: UINT;
begin
  p := PUAHDrawMenuItem(lp);
  FillChar(buf, SizeOf(buf), 0);
  FillChar(mii, SizeOf(mii), 0); // Default(T) is Delphi 2009+
  mii.cbSize := SizeOf(mii);
  mii.fMask := MIIM_STRING;
  mii.dwTypeData := @buf;
  mii.cch := high(buf);
  GetMenuItemInfoW(p.um.hMenu, p.umi.iPosition, true, mii);
  bg := fBarColor;
  if (p.dis.itemState and (ODS_HOTLIGHT_ or ODS_SELECTED)) <> 0 then
    bg := fHotColor; // hovered or opened
  br := CreateSolidBrush(ColorToRGB(bg));
  FillRect(p.um.hdc, p.dis.rcItem, br);
  DeleteObject(br);
  SetBkMode(p.um.hdc, TRANSPARENT);
  SetTextColor(p.um.hdc, ColorToRGB(fTextColor));
  flags := DT_CENTER or DT_SINGLELINE or DT_VCENTER;
  if (p.dis.itemState and ODS_NOACCEL_) <> 0 then
    flags := flags or DT_HIDEPREFIX;
  r := p.dis.rcItem;
  DrawTextW(p.um.hdc, buf, -1, r, flags); // the menu font is already selected
end;

procedure TDarkMenuBar.DrawBottomLine;
var
  rc, rw: TRect;
  dc: HDC;
  br: HBRUSH;
begin
  GetClientRect(fForm.Handle, rc);
  MapWindowPoints(fForm.Handle, 0, rc, 2);
  GetWindowRect(fForm.Handle, rw);
  OffsetRect(rc, -rw.Left, -rw.Top);
  rc.Bottom := rc.Top; // the line sits just above the client area
  dec(rc.Top);
  dc := GetWindowDC(fForm.Handle);
  if dc = 0 then
    exit;
  br := CreateSolidBrush(ColorToRGB(fBarColor));
  FillRect(dc, rc, br);
  DeleteObject(br);
  ReleaseDC(fForm.Handle, dc);
end;

end.

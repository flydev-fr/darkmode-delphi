/// palette -> VCL control tree: the piece that makes a code-built UI themable.
// ui.theme.manager handles the mechanical Win32 side (title bar, app mode,
// per-HWND themes) and then raises OnApplyControls so the project can colour
// its own controls. Doing that by hand means naming every control, which is
// exactly what a form that builds its UI in code tends not to keep a field for
// - one forgotten local TPanel or TLabel and half the window stays light.
//
// ThemeControlTree walks the control tree instead and colours by CLASS, so a
// control cannot be missed: locals, controls added later, controls on nested
// panels. The form's OnApplyControls then only has to state the exceptions
// (a log memo that wants LogBg rather than EditBg, a read-only edit that
// should look disabled...) instead of the whole inventory.
//
// Written to the Delphi 7 language: protected properties are reached with the
// classic class-access typecast, and properties that only exist on newer VCLs
// (ParentBackground) go through TypInfo RTTI so this still compiles where they
// do not exist.
unit ui.theme.vcl;

interface

uses
  Windows,
  SysUtils,
  Classes,
  Graphics,
  Controls,
  Forms,
  StdCtrls,
  ExtCtrls,
  Grids,
  TypInfo,
  ui.theme.palette;

/// blend two colours; Amount is the weight of B, in [0..1]
// - lives here rather than in ui.theme.palette so that unit stays untouched
function BlendColor(A, B: TColor; Amount: Double): TColor;

/// assign a published ordinal property if this VCL version actually has it
procedure SetOrdPropIfPublished(Instance: TObject; const PropName: string;
  Value: Integer);

/// colour Root and every descendant control from the palette, by class
procedure ThemeControlTree(Root: TWinControl; const Pal: TDarkPalette;
  Dark: Boolean);

/// force a window handle for every child, so the Win32 theme can be applied
// - child HWNDs are created lazily; ui.theme.native can only theme real ones
procedure EnsureChildHandles(C: TWinControl);

implementation

uses
  ui.theme.native;

type
  // the classic access typecast: Color, Font, ParentColor and ParentFont are
  // protected on TControl and only published by individual descendants
  TCtl = class(TControl);

function BlendColor(A, B: TColor; Amount: Double): TColor;

  function Mix(RgbA, RgbB, Shift: Integer): Integer;
  var
    ca, cb: Integer;
  begin
    ca := (RgbA shr Shift) and $FF;
    cb := (RgbB shr Shift) and $FF;
    result := Round(ca + (cb - ca) * Amount);
    if result < 0 then
      result := 0
    else if result > 255 then
      result := 255;
  end;

var
  ra, rb: Integer;
begin
  if Amount <= 0 then
  begin
    result := A;
    exit;
  end;
  if Amount >= 1 then
  begin
    result := B;
    exit;
  end;
  ra := ColorToRGB(A);
  rb := ColorToRGB(B);
  result := TColor(Mix(ra, rb, 0) or (Mix(ra, rb, 8) shl 8) or
    (Mix(ra, rb, 16) shl 16));
end;

procedure SetOrdPropIfPublished(Instance: TObject; const PropName: string;
  Value: Integer);
var
  Info: PPropInfo;
begin
  { GetPropInfo + the PPropInfo overload of SetOrdProp rather than the
    by-name overloads: these two have existed in TypInfo since Delphi 1,
    which keeps this working on the oldest compiler we target. }
  if Instance = nil then
    exit;
  Info := GetPropInfo(Instance, PropName);
  if Info <> nil then
    SetOrdProp(Instance, Info, Value);
end;

procedure ThemeOneControl(C: TControl; const Pal: TDarkPalette; Dark: Boolean);
begin
  { Order matters: test the most specific classes first. TMemo and TEdit are
    both TCustomEdit, TCheckBox and TRadioButton are both TButtonControl. }

  if C is TCustomForm then
  begin
    TCtl(C).Color := TColor(Pal.Bg);
    TCtl(C).Font.Color := TColor(Pal.Text);
  end

  else if C is TCustomPanel then
  begin
    { A themed TPanel with ParentBackground=True paints the parent's theme
      background and ignores Color completely - the single most common reason
      a "dark" form still shows light bars once visual styles are enabled. }
    SetOrdPropIfPublished(C, 'ParentBackground', 0);
    TCtl(C).Color := TColor(Pal.Panel);
    TCtl(C).Font.Color := TColor(Pal.Text);
  end

  else if C is TCustomGrid then
  begin
    { Cells are painted by ui.theme.grid; this only covers the dead strip
      beyond the last row/column, which the VCL fills with Color. }
    TCtl(C).Color := TColor(Pal.Panel);
    TCtl(C).Font.Color := TColor(Pal.Text);
  end

  else if (C is TCustomEdit) or (C is TCustomComboBox) or
          (C is TCustomListBox) then
  begin
    TCtl(C).Color := TColor(Pal.EditBg);
    TCtl(C).Font.Color := TColor(Pal.Text);
  end

  else if C is TCustomGroupBox then
  begin
    TCtl(C).Color := TColor(Pal.Panel);
    TCtl(C).Font.Color := TColor(Pal.Accent);
  end

  else if (C is TCustomCheckBox) or (C is TRadioButton) then
  begin
    { Native BUTTON controls: Windows asks the parent for the background
      brush, so Color must match the surface they sit on or they show a
      light rectangle around the caption. }
    TCtl(C).ParentColor := True;
    TCtl(C).Font.Color := TColor(Pal.Text);
  end

  else if C is TButtonControl then
  begin
    { TButton / TBitBtn: a push button ignores Color entirely, and its caption
      colour comes from the DarkMode_Explorer theme applied by ui.theme.native.
      Touching Font here would only fight that, so leave it alone. }
  end

  else if C is TCustomLabel then
  begin
    TCtl(C).ParentColor := True; // sit on whatever panel owns it
    TCtl(C).Font.Color := TColor(Pal.Text);
  end

  else if C is TGraphicControl then
    TCtl(C).Font.Color := TColor(Pal.Text)

  else if C is TWinControl then
  begin
    TCtl(C).Color := TColor(Pal.Panel);
    TCtl(C).Font.Color := TColor(Pal.Text);
  end;
end;

procedure ThemeControlTree(Root: TWinControl; const Pal: TDarkPalette;
  Dark: Boolean);
var
  i: Integer;
  Child: TControl;
begin
  if Root = nil then
    exit;
  ThemeOneControl(Root, Pal, Dark);
  for i := 0 to Root.ControlCount - 1 do
  begin
    Child := Root.Controls[i];
    if Child is TWinControl then
      ThemeControlTree(TWinControl(Child), Pal, Dark)
    else
      ThemeOneControl(Child, Pal, Dark);
  end;
end;

procedure EnsureChildHandles(C: TWinControl);
var
  i: Integer;
begin
  if C = nil then
    exit;
  C.HandleNeeded;
  for i := 0 to C.ControlCount - 1 do
    if C.Controls[i] is TWinControl then
      EnsureChildHandles(TWinControl(C.Controls[i]));
end;

end.

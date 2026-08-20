/// dark frames and captions for VCL TGroupBox.
// The themed BUTTON/BP_GROUPBOX part has no dark variant: the etched frame
// stays light and the caption is drawn with the theme's (near black) text
// color, both unreadable on a dark surface. There is no text/frame color API,
// so we let the default paint run (it also paints the graphic children) and
// overdraw the frame and caption with palette colors right after.
// Caveat: controls placed inside the caption strip (the topmost text-height
// rows) or within 3px of the frame edges would be painted over.
unit ui.theme.groupbox;

interface

uses
  Windows,
  Messages,
  Classes,
  Graphics,
  Controls,
  StdCtrls;

type
  /// subclasses one TGroupBox to re-color its frame and caption when active
  // - create after the group box, free before it (restores WindowProc)
  TDarkGroupBox = class
  private
    fBox: TCustomGroupBox;
    fOldProc: TWndMethod;
    fActive: boolean;
    fBackColor, fTextColor, fBorderColor: TColor;
    procedure HookProc(var Msg: TMessage);
    procedure OverdrawFrame;
  public
    constructor Create(aBox: TCustomGroupBox);
    destructor Destroy; override;
    /// switch dark drawing on/off and set the colors, then repaint the box
    procedure Update(aActive: boolean; aBack, aText, aBorder: TColor);
  end;

implementation

type
  TGroupBoxAccess = class(TCustomGroupBox); // expose the protected Caption

{ TDarkGroupBox }

constructor TDarkGroupBox.Create(aBox: TCustomGroupBox);
begin
  fBox := aBox;
  fOldProc := fBox.WindowProc;
  fBox.WindowProc := HookProc;
end;

destructor TDarkGroupBox.Destroy;
begin
  if fBox <> nil then
    fBox.WindowProc := fOldProc;
  inherited Destroy;
end;

procedure TDarkGroupBox.Update(aActive: boolean; aBack, aText, aBorder: TColor);
begin
  fActive := aActive;
  fBackColor := aBack;
  fTextColor := aText;
  fBorderColor := aBorder;
  if fBox.HandleAllocated then
    InvalidateRect(fBox.Handle, nil, true);
end;

procedure TDarkGroupBox.HookProc(var Msg: TMessage);
begin
  fOldProc(Msg); // default paint first: frame, caption AND graphic children
  if fActive and (Msg.Msg = WM_PAINT) then
    OverdrawFrame;
end;

procedure TDarkGroupBox.OverdrawFrame;
var
  dc: HDC;
  c: TCanvas;
  txt: string;
  th, mid, w, h: integer;
begin
  if not fBox.HandleAllocated then
    exit;
  dc := GetDC(fBox.Handle);
  c := TCanvas.Create;
  try
    c.Handle := dc;
    c.Font := TGroupBoxAccess(fBox).Font;
    txt := TGroupBoxAccess(fBox).Caption;
    th := c.TextHeight('Wg');
    mid := th div 2; // the frame's top line runs through the caption middle
    w := fBox.Width;
    h := fBox.Height;

    c.Brush.Color := fBackColor;
    // erase the native light frame and caption
    c.FillRect(Rect(0, 0, w, th + 2));          // caption strip + top line
    c.FillRect(Rect(0, th + 2, 3, h));          // left edge
    c.FillRect(Rect(w - 3, th + 2, w, h));      // right edge
    c.FillRect(Rect(0, h - 3, w, h));           // bottom edge

    // palette frame, then the caption cut into its top line
    c.Brush.Color := fBorderColor;
    c.FrameRect(Rect(0, mid, w, h));
    if txt <> '' then
    begin
      c.Brush.Color := fBackColor;
      c.Font.Color := fTextColor;
      c.TextOut(8, 0, txt);
    end;
  finally
    c.Handle := 0;
    c.Free;
    ReleaseDC(fBox.Handle, dc);
  end;
end;

end.

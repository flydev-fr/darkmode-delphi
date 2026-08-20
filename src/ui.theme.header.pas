/// dark list-view column headers for VCL TListView.
// The 'ItemsView' dark theme (see ui.theme.native) only darkens the header
// chrome: caption text is still drawn with the default (black) color, which
// is unreadable on a dark header. The header control has no text-color API,
// so we intercept its NM_CUSTOMDRAW (sent to the parent list-view) and draw
// background + caption + separator ourselves - same approach as Notepad++.
unit ui.theme.header;

interface

uses
  Windows,
  Messages,
  CommCtrl,
  Classes,
  Graphics,
  Controls,
  ComCtrls;

type
  /// subclasses one TListView to owner-draw its header when active
  // - create after the list-view, free before it (restores WindowProc)
  TDarkListViewHeader = class
  private
    fLv: TListView;
    fOldProc: TWndMethod;
    fActive: boolean;
    fBackColor, fTextColor, fSepColor: TColor;
    procedure HookProc(var Msg: TMessage);
    function HandleHeaderCustomDraw(var Msg: TMessage): boolean;
  public
    constructor Create(aListView: TListView);
    destructor Destroy; override;
    /// switch dark drawing on/off and set the colors, then repaint the header
    procedure Update(aActive: boolean; aBack, aText, aSep: TColor);
  end;

implementation

{ TDarkListViewHeader }

constructor TDarkListViewHeader.Create(aListView: TListView);
begin
  fLv := aListView;
  fOldProc := fLv.WindowProc;
  fLv.WindowProc := HookProc;
end;

destructor TDarkListViewHeader.Destroy;
begin
  if fLv <> nil then
    fLv.WindowProc := fOldProc;
  inherited Destroy;
end;

procedure TDarkListViewHeader.Update(aActive: boolean;
  aBack, aText, aSep: TColor);
var
  hdr: HWND;
begin
  fActive := aActive;
  fBackColor := aBack;
  fTextColor := aText;
  fSepColor := aSep;
  if fLv.HandleAllocated then
  begin
    hdr := ListView_GetHeader(fLv.Handle);
    if hdr <> 0 then
      InvalidateRect(hdr, nil, true);
  end;
end;

procedure TDarkListViewHeader.HookProc(var Msg: TMessage);
begin
  if fActive and (Msg.Msg = WM_NOTIFY) and HandleHeaderCustomDraw(Msg) then
    exit; // fully handled: do not let the default paint over it
  fOldProc(Msg);
end;

function TDarkListViewHeader.HandleHeaderCustomDraw(var Msg: TMessage): boolean;

  procedure Fill(dc: HDC; const r: TRect; col: TColor);
  var
    br: HBRUSH;
  begin
    br := CreateSolidBrush(ColorToRGB(col));
    FillRect(dc, r, br);
    DeleteObject(br);
  end;

var
  cd: PNMCustomDraw;
  hdr: HWND;
  r, sep: TRect;
  txt: string;
  idx: integer;
  oldFont: HGDIOBJ;
begin
  result := false;
  if not fLv.HandleAllocated then
    exit;
  hdr := ListView_GetHeader(fLv.Handle);
  cd := PNMCustomDraw(Msg.LParam);
  if (hdr = 0) or (cd.hdr.hwndFrom <> hdr) or
     (integer(cd.hdr.code) <> NM_CUSTOMDRAW) then
    exit;
  case cd.dwDrawStage of
    CDDS_PREPAINT:
      begin
        // paint the full band (incl. the area right of the last column)
        Fill(cd.hdc, cd.rc, fBackColor);
        Msg.Result := CDRF_NOTIFYITEMDRAW;
        result := true;
      end;
    CDDS_ITEMPREPAINT:
      begin
        idx := integer(cd.dwItemSpec);
        // some comctl32 versions leave cd.rc empty at item stage: ask again
        if SendMessage(hdr, HDM_GETITEMRECT, idx, LPARAM(@r)) = 0 then
          r := cd.rc;
        Fill(cd.hdc, r, fBackColor);
        sep := Rect(r.Right - 1, r.Top + 3, r.Right, r.Bottom - 3);
        Fill(cd.hdc, sep, fSepColor);
        if (idx >= 0) and (idx < fLv.Columns.Count) then
          txt := fLv.Columns[idx].Caption
        else
          txt := '';
        if txt <> '' then
        begin
          SetBkMode(cd.hdc, TRANSPARENT);
          SetTextColor(cd.hdc, ColorToRGB(fTextColor));
          oldFont := SelectObject(cd.hdc,
            HGDIOBJ(SendMessage(hdr, WM_GETFONT, 0, 0)));
          Inc(r.Left, 6);
          Dec(r.Right, 6);
          DrawText(cd.hdc, PChar(txt), Length(txt), r,
            DT_SINGLELINE or DT_VCENTER or DT_LEFT or DT_END_ELLIPSIS or
            DT_NOPREFIX);
          if oldFont <> 0 then
            SelectObject(cd.hdc, oldFont);
        end;
        Msg.Result := CDRF_SKIPDEFAULT;
        result := true;
      end;
  end;
end;

end.

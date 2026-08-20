/// one-object VCL dark/light theming - the reusable orchestration layer.
// Owns everything mechanical: dark title bar + app mode + per-control Win32
// themes (ui.theme.native), owner-drawn list-view headers (ui.theme.header),
// owner-drawn menu bar (ui.theme.menubar), and palette-colored grid lines.
//
// Per-project responsibilities (the two seams):
//  - the palette VALUES: pass any TDarkPalette to Apply (start from
//    ui.theme.palette.DefaultPalette and rebrand fields);
//  - which control wears which palette role: assign VCL Color/Font.Color in
//    the OnApplyControls event (called by Apply after the Win32 work).
//
// Usage (see samples/theme/sample.theme.main.pas for a live example):
//   fTheme := TDarkThemeManager.Create(Self);       // in the form constructor
//   fTheme.OnApplyControls := StyleControls;        // app-specific colors
//   fTheme.AttachListView(fMyList);                 // per report list-view
//   fTheme.AttachComboBox(fMyCombo);                // editable/list surfaces
//   fTheme.Apply(true, DefaultPalette(true));       // or on toggle
//   procedure TMyForm.DoShow; ... fTheme.EnsureWindowTreeThemed; // once shown
//   destructor: fTheme.Free BEFORE the controls die (restores WindowProcs).
//
// Caveat worth keeping: never re-assign TRichEdit.Font.* on theme change -
// it re-applies the font to ALL text and wipes per-line colors; only swap
// the Color (background) in OnApplyControls.
unit ui.theme.manager;

interface

uses
  Windows,
  Messages,
  CommCtrl,
  Classes,
  Graphics,
  Controls,
  Forms,
  StdCtrls,
  ComCtrls,
  ui.theme.palette,
  ui.theme.native,
  ui.theme.header,
  ui.theme.menubar,
  ui.theme.groupbox;

type
  TDarkThemeManager = class;

  TDarkTrackBarHook = class
  private
    fTrack: TTrackBar;
    fManager: TDarkThemeManager;
    fOldWindowProc: TWndMethod;
    procedure WindowProc(var Msg: TMessage);
  public
    constructor Create(ATrack: TTrackBar; AManager: TDarkThemeManager);
    destructor Destroy; override;
  end;

  TDarkListEntry = record
    LV: TListView;
    Hook: TDarkListViewHeader;
  end;

  TDarkComboEntry = record
    Combo: TCustomComboBox;
  end;

  TDarkThemeManager = class
  private
    fForm: TCustomForm;
    fMenuBar: TDarkMenuBar;
    fLists: array of TDarkListEntry;
    fCombos: array of TDarkComboEntry;
    fTracks: array of TDarkTrackBarHook;
    fGroups: array of TDarkGroupBox;
    fDark: boolean;
    fPal: TDarkPalette;
    fTreeThemed: boolean;
    fOnApplyControls: TNotifyEvent;
    procedure UpdateList(const Entry: TDarkListEntry);
    procedure UpdateCombo(const Entry: TDarkComboEntry);
    procedure UpdateTrack(Hook: TDarkTrackBarHook);
    procedure UpdateGroup(Hook: TDarkGroupBox);
    procedure ListAdvancedDraw(Sender: TCustomListView; const ARect: TRect;
      Stage: TCustomDrawStage; var DefaultDraw: Boolean);
  public
    constructor Create(aForm: TCustomForm);
    destructor Destroy; override;
    /// hook one report-mode TListView: dark header captions + palette grid
    // - replaces the native GridLines (whose color is white-on-dark) with
    //   palette-colored lines drawn in OnAdvancedCustomDraw
    procedure AttachListView(LV: TListView);
    /// hook one TComboBox: native DarkMode_CFD themes only its chrome;
    // this also colors the editable field and drop-down list from the palette
    procedure AttachComboBox(Combo: TCustomComboBox);
    /// hook one TTrackBar: palette-colored channel/thumb in dark mode
    procedure AttachTrackBar(Track: TTrackBar);
    /// hook one TGroupBox: the themed frame/caption have no dark variant,
    // so they are overdrawn with Palette.Border / Palette.Accent when dark
    procedure AttachGroupBox(GB: TCustomGroupBox);
    /// switch the whole form between dark and light with the given palette
    procedure Apply(aDark: boolean; const aPalette: TDarkPalette);
    /// call once from the form's DoShow: child HWNDs only exist at show time
    procedure EnsureWindowTreeThemed;
    property Dark: boolean read fDark;
    property Palette: TDarkPalette read fPal;
    /// app-specific styling: assign your controls' Color/Font.Color here
    property OnApplyControls: TNotifyEvent
      read fOnApplyControls write fOnApplyControls;
  end;

implementation

type
  TDarkComboAccess = class(TCustomComboBox);
  TDarkTrackBarAccess = class(TTrackBar);

{ TDarkThemeManager }

constructor TDarkThemeManager.Create(aForm: TCustomForm);
begin
  fForm := aForm;
  fPal := DefaultPalette({dark=}true);
  fMenuBar := TDarkMenuBar.Create(aForm); // harmless when the form has no menu
end;

destructor TDarkThemeManager.Destroy;
var
  i: integer;
begin
  for i := 0 to high(fLists) do
    fLists[i].Hook.Free; // restores each list-view's WindowProc
  fLists := nil;
  fCombos := nil; // controls are owned by the form
  for i := 0 to high(fTracks) do
    fTracks[i].Free; // restores each track bar's WindowProc
  fTracks := nil;
  for i := 0 to high(fGroups) do
    fGroups[i].Free; // restores each group box's WindowProc
  fGroups := nil;
  fMenuBar.Free; // restores the form's WindowProc
  fMenuBar := nil;
  inherited Destroy;
end;

{ TDarkTrackBarHook }

constructor TDarkTrackBarHook.Create(ATrack: TTrackBar;
  AManager: TDarkThemeManager);
begin
  inherited Create;
  fTrack := ATrack;
  fManager := AManager;
  fOldWindowProc := ATrack.WindowProc;
  ATrack.WindowProc := WindowProc;
end;

destructor TDarkTrackBarHook.Destroy;
begin
  if fTrack <> nil then
    fTrack.WindowProc := fOldWindowProc;
  inherited Destroy;
end;

procedure TDarkTrackBarHook.WindowProc(var Msg: TMessage);
var
  Draw: PNMCustomDraw;
  Brush: HBRUSH;
  Channel: TRect;
begin
  if (Msg.Msg = CN_NOTIFY) and (Msg.LParam <> 0) and
     (PNMHdr(Msg.LParam).code = NM_CUSTOMDRAW) and fManager.Dark then
  begin
    Draw := PNMCustomDraw(Msg.LParam);
    case Draw.dwDrawStage of
      CDDS_PREPAINT:
        begin
          Channel := Rect(8, fTrack.ClientHeight div 2 - 2,
            fTrack.ClientWidth - 8, fTrack.ClientHeight div 2 + 2);
          Brush := CreateSolidBrush(ColorToRGB(fManager.Palette.Border));
          FillRect(Draw.hdc, Channel, Brush);
          DeleteObject(Brush);
          Msg.Result := CDRF_NOTIFYITEMDRAW;
        end;
      CDDS_ITEMPREPAINT:
        case Draw.dwItemSpec of
          TBCD_CHANNEL:
            Msg.Result := CDRF_SKIPDEFAULT;
          TBCD_THUMB:
            begin
              Brush := CreateSolidBrush(ColorToRGB(fManager.Palette.Accent));
              FillRect(Draw.hdc, Draw.rc, Brush);
              DeleteObject(Brush);
              Msg.Result := CDRF_SKIPDEFAULT;
            end;
          TBCD_TICS:
            Msg.Result := CDRF_SKIPDEFAULT;
        else
          Msg.Result := CDRF_DODEFAULT;
        end;
    else
      Msg.Result := CDRF_DODEFAULT;
    end;
    Exit;
  end;
  fOldWindowProc(Msg);
end;

procedure TDarkThemeManager.AttachListView(LV: TListView);
var
  n: integer;
begin
  n := length(fLists);
  SetLength(fLists, n + 1);
  fLists[n].LV := LV;
  fLists[n].Hook := TDarkListViewHeader.Create(LV);
  LV.OnAdvancedCustomDraw := ListAdvancedDraw;
  UpdateList(fLists[n]); // pick up the current theme immediately
end;

procedure TDarkThemeManager.UpdateList(const Entry: TDarkListEntry);
begin
  Entry.Hook.Update(fDark, fPal.HeaderBg, fPal.HeaderText, fPal.HeaderSep);
  Entry.LV.GridLines := not fDark; // native grid is only usable on light
  Entry.LV.Invalidate;
end;

procedure TDarkThemeManager.AttachComboBox(Combo: TCustomComboBox);
var
  i, n: integer;
begin
  for i := 0 to high(fCombos) do
    if fCombos[i].Combo = Combo then
      exit;
  n := length(fCombos);
  SetLength(fCombos, n + 1);
  fCombos[n].Combo := Combo;
  UpdateCombo(fCombos[n]);
end;

procedure TDarkThemeManager.UpdateCombo(const Entry: TDarkComboEntry);
begin
  { DarkMode_CFD supplies the border, arrow and focus ring, but Windows still
    asks the VCL control brush/font for the edit and list client areas. }
  TDarkComboAccess(Entry.Combo).Color := TColor(fPal.EditBg);
  TDarkComboAccess(Entry.Combo).Font.Color := TColor(fPal.Text);
  if Entry.Combo.HandleAllocated then
  begin
    ApplyDarkThemeToWindowTree(Entry.Combo.Handle, fDark);
    Entry.Combo.Invalidate;
  end;
end;

procedure TDarkThemeManager.AttachTrackBar(Track: TTrackBar);
var
  I, N: Integer;
begin
  for I := 0 to High(fTracks) do
    if fTracks[I].fTrack = Track then Exit;
  N := Length(fTracks);
  SetLength(fTracks, N + 1);
  fTracks[N] := TDarkTrackBarHook.Create(Track, Self);
  UpdateTrack(fTracks[N]);
end;

procedure TDarkThemeManager.UpdateTrack(Hook: TDarkTrackBarHook);
begin
  TDarkTrackBarAccess(Hook.fTrack).Color := TColor(fPal.Bg);
  if Hook.fTrack.HandleAllocated then
    ApplyDarkThemeToWindowTree(Hook.fTrack.Handle, fDark);
  Hook.fTrack.Invalidate;
end;

procedure TDarkThemeManager.AttachGroupBox(GB: TCustomGroupBox);
var
  n: integer;
begin
  n := length(fGroups);
  SetLength(fGroups, n + 1);
  fGroups[n] := TDarkGroupBox.Create(GB);
  UpdateGroup(fGroups[n]); // pick up the current theme immediately
end;

procedure TDarkThemeManager.UpdateGroup(Hook: TDarkGroupBox);
begin
  Hook.Update(fDark, fPal.Bg, fPal.Accent, fPal.Border);
end;

procedure TDarkThemeManager.Apply(aDark: boolean;
  const aPalette: TDarkPalette);
var
  i: integer;
begin
  fDark := aDark;
  fPal := aPalette;
  // app mode + dark title bar + Win32 control themes over the window tree
  SetDarkMode(fForm.Handle, aDark);
  fMenuBar.Update(aDark, fPal.Panel, fPal.Text, fPal.EditBg);
  for i := 0 to high(fLists) do
    UpdateList(fLists[i]);
  for i := 0 to high(fCombos) do
    UpdateCombo(fCombos[i]);
  for i := 0 to high(fTracks) do
    UpdateTrack(fTracks[i]);
  for i := 0 to high(fGroups) do
    UpdateGroup(fGroups[i]);
  if Assigned(fOnApplyControls) then
    fOnApplyControls(Self); // the project paints its own controls
  fForm.Repaint;
end;

procedure TDarkThemeManager.EnsureWindowTreeThemed;

  procedure EnsureHandles(C: TWinControl);
  var
    i: integer;
  begin
    C.HandleNeeded;
    for i := 0 to C.ControlCount - 1 do
      if C.Controls[i] is TWinControl then
        EnsureHandles(TWinControl(C.Controls[i]));
  end;

begin
  if fTreeThemed then
    exit;
  fTreeThemed := true;
  EnsureHandles(fForm);
  ApplyDarkThemeToWindowTree(fForm.Handle, fDark);
end;

procedure TDarkThemeManager.ListAdvancedDraw(Sender: TCustomListView;
  const ARect: TRect; Stage: TCustomDrawStage; var DefaultDraw: Boolean);
var
  lv: TListView;
  c: TCanvas;
  hdr: HWND;
  wr, r0: TRect;
  top, rowH, x, y, i: integer;
begin
  DefaultDraw := true;
  if (Stage <> cdPostPaint) or not fDark then
    exit; // light mode uses the native gray grid (GridLines := true)
  lv := Sender as TListView;
  c := lv.Canvas;
  top := 0;
  hdr := ListView_GetHeader(lv.Handle);
  if (hdr <> 0) and GetWindowRect(hdr, wr) then
    top := wr.Bottom - wr.Top;
  if lv.Items.Count > 0 then
  begin
    r0 := lv.Items[0].DisplayRect(drBounds);
    rowH := r0.Bottom - r0.Top;
    y := r0.Top; // scroll-aware top of the first row
  end
  else
  begin
    rowH := c.TextHeight('Ag') + 1; // approximate rows while the list is empty
    y := top;
  end;
  if rowH <= 0 then
    exit;
  c.Pen.Color := fPal.Grid;
  while y < ARect.Bottom do
  begin
    inc(y, rowH);
    if y > top then
    begin
      c.MoveTo(ARect.Left, y);
      c.LineTo(ARect.Right, y);
    end;
  end;
  x := -GetScrollPos(lv.Handle, SB_HORZ);
  for i := 0 to lv.Columns.Count - 1 do
  begin
    inc(x, lv.Columns[i].Width);
    if x > 0 then
    begin
      c.MoveTo(x - 1, top);
      c.LineTo(x - 1, ARect.Bottom);
    end;
  end;
end;

end.

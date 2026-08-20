/// palette-drawn cells for VCL TStringGrid.
// ui.theme.header covers TListView; a TStringGrid needs its own treatment
// because it cannot be darkened with properties alone:
//  - fixed (header) cells are finished with a 3D DrawEdge bevel in clBtnFace,
//    and FixedColor only tints the fill, never those etched light edges;
//  - the grid lines are drawn with a colour taken from the active theme and no
//    public property overrides it, so on a dark surface they come out white;
//  - the selection is painted with clHighlight, ignoring the palette.
//
// So this hook takes the cells over completely. Switching DefaultDrawing off
// makes the VCL skip the background fill, the bevel, the highlight and the
// focus rect (it then only calls OnDrawCell), the native line options are
// removed, and every cell - background, separator, caption and an optional
// check column - is drawn from the palette instead.
//
// Delphi 7 note: DrawingStyle (gdsThemed by default since Delphi 2007, which
// would re-theme the fixed cells over our paint) is read and written through
// TypInfo RTTI, so this unit still compiles on Delphi 7 where that property
// does not exist - there it finds nothing and does nothing, which is correct
// because Delphi 7 grids are always classic anyway.
unit ui.theme.grid;

interface

uses
  Windows,
  Classes,
  Graphics,
  Controls,
  Grids,
  TypInfo,
  ui.theme.palette,
  ui.theme.vcl;

type
  /// lets the host override the computed colours of a single cell
  // - e.g. to paint a status column in Palette.Good / Palette.Bad
  TDarkGridCellColorEvent = procedure(Sender: TObject; ACol, ARow: Integer;
    var Background, Foreground: TColor) of object;

  /// takes over the painting of one TStringGrid with palette colours
  // - create after the grid, free before it (restores the previous settings)
  TDarkStringGrid = class
  private
    fGrid: TStringGrid;
    fPal: TDarkPalette;
    fDark: Boolean;
    fCheckColumn: Integer;
    fCheckedText: string;
    fOnCellColor: TDarkGridCellColorEvent;
    // saved so the destructor can hand the grid back exactly as it was
    fOldDrawCell: TDrawCellEvent;
    fOldOptions: TGridOptions;
    fOldDefaultDrawing: Boolean;
    fOldColor: TColor;
    fOldFixedColor: TColor;
    fOldFontColor: TColor;
    fOldDrawingStyle: Integer;
    fDrawingStyleProp: PPropInfo; // nil when the VCL has no such property
    procedure DrawCellEvent(Sender: TObject; ACol, ARow: Longint;
      Rect: TRect; State: TGridDrawState);
    procedure DrawCheckMark(Canvas: TCanvas; const CellRect: TRect;
      Checked: Boolean);
  public
    constructor Create(aGrid: TStringGrid);
    destructor Destroy; override;
    /// re-colour the grid; call again on every dark/light switch
    procedure Update(aDark: Boolean; const aPalette: TDarkPalette);
    /// column index painted as a check box instead of text (-1 = none)
    property CheckColumn: Integer read fCheckColumn write fCheckColumn;
    /// the cell text meaning "checked" in CheckColumn
    property CheckedText: string read fCheckedText write fCheckedText;
    /// optional per-cell colour override
    property OnCellColor: TDarkGridCellColorEvent
      read fOnCellColor write fOnCellColor;
  end;

implementation

const
  GRID_LINE_OPTIONS: TGridOptions =
    [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine];
  DRAWING_STYLE_PROP = 'DrawingStyle';
  GDS_CLASSIC = 0;          // TGridDrawingStyle.gdsClassic
  MIN_TEXT_CONTRAST = 4.5;  // WCAG AA for normal-size text
  MAX_CONTRAST_STEPS = 8;   // bound on the readability correction below

{ TDarkStringGrid }

constructor TDarkStringGrid.Create(aGrid: TStringGrid);
begin
  inherited Create;
  fGrid := aGrid;
  fCheckColumn := -1;
  fCheckedText := '[x]';
  fPal := DefaultPalette({dark=}true);

  fOldDrawCell := fGrid.OnDrawCell;
  fOldOptions := fGrid.Options;
  fOldDefaultDrawing := fGrid.DefaultDrawing;
  fOldColor := fGrid.Color;
  fOldFixedColor := fGrid.FixedColor;
  fOldFontColor := fGrid.Font.Color;
  { GetPropInfo + the PPropInfo overloads have existed since Delphi 1; on a
    VCL without DrawingStyle this simply stays nil and nothing is touched. }
  fDrawingStyleProp := GetPropInfo(fGrid, DRAWING_STYLE_PROP);
  if fDrawingStyleProp <> nil then
    fOldDrawingStyle := GetOrdProp(fGrid, fDrawingStyleProp);

  // take the cells over: no VCL background, bevel, highlight or focus rect,
  // and no native grid lines - DrawCellEvent draws all of it from the palette
  fGrid.DefaultDrawing := False;
  fGrid.Options := fGrid.Options - GRID_LINE_OPTIONS;
  if fDrawingStyleProp <> nil then
    SetOrdProp(fGrid, fDrawingStyleProp, GDS_CLASSIC);
  fGrid.OnDrawCell := DrawCellEvent;
end;

destructor TDarkStringGrid.Destroy;
begin
  if fGrid <> nil then
  begin
    fGrid.OnDrawCell := fOldDrawCell;
    fGrid.DefaultDrawing := fOldDefaultDrawing;
    fGrid.Options := fOldOptions;
    fGrid.Color := fOldColor;
    fGrid.FixedColor := fOldFixedColor;
    fGrid.Font.Color := fOldFontColor;
    if fDrawingStyleProp <> nil then
      SetOrdProp(fGrid, fDrawingStyleProp, fOldDrawingStyle);
  end;
  inherited Destroy;
end;

procedure TDarkStringGrid.Update(aDark: Boolean; const aPalette: TDarkPalette);
begin
  fDark := aDark;
  fPal := aPalette;
  if fGrid = nil then
    exit;
  // the dead strip beyond the last row/column is filled by the VCL with Color
  fGrid.Color := TColor(fPal.Panel);
  fGrid.FixedColor := TColor(fPal.HeaderBg);
  fGrid.Font.Color := TColor(fPal.Text);
  fGrid.Invalidate;
end;

procedure TDarkStringGrid.DrawCheckMark(Canvas: TCanvas;
  const CellRect: TRect; Checked: Boolean);
const
  BOX = 13;
var
  cx, cy: Integer;
  chk: TRect;
begin
  cx := (CellRect.Left + CellRect.Right) div 2;
  cy := (CellRect.Top + CellRect.Bottom) div 2;
  chk.Left := cx - BOX div 2;
  chk.Top := cy - BOX div 2;
  chk.Right := chk.Left + BOX;
  chk.Bottom := chk.Top + BOX;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := TColor(fPal.EditBg);
  Canvas.FillRect(chk);
  Canvas.Brush.Color := TColor(fPal.Border);
  Canvas.FrameRect(chk);
  if not Checked then
    exit;
  Canvas.Pen.Color := TColor(fPal.Good);
  Canvas.Pen.Width := 2;
  Canvas.MoveTo(chk.Left + 3, cy);
  Canvas.LineTo(cx - 1, chk.Bottom - 4);
  Canvas.LineTo(chk.Right - 3, chk.Top + 3);
  Canvas.Pen.Width := 1;
end;

procedure TDarkStringGrid.DrawCellEvent(Sender: TObject; ACol, ARow: Longint;
  Rect: TRect; State: TGridDrawState);
var
  Canvas: TCanvas;
  bg, fg, line: TColor;
  IsFixed, IsSelected: Boolean;
  s: string;
  x, y, Steps: Integer;
  Weight: Double;
begin
  Canvas := fGrid.Canvas;
  IsFixed := gdFixed in State;
  IsSelected := (not IsFixed) and (gdSelected in State);

  if IsFixed then
  begin
    bg := TColor(fPal.HeaderBg);
    fg := TColor(fPal.HeaderText);
    line := TColor(fPal.HeaderSep);
  end
  else
  begin
    line := TColor(fPal.Grid);
    fg := TColor(fPal.Text);
    if IsSelected then
    begin
      { A blend rather than the raw accent: on the dark palette the accent is
        a light blue and Palette.Text would sit on it at about 2:1. Blended
        into the panel colour it lands near 4.8:1, i.e. WCAG AA. }
      if fDark then
        Weight := 0.45
      else
        Weight := 0.25;
      bg := BlendColor(TColor(fPal.Panel), TColor(fPal.Accent), Weight);
    end
    else
      bg := TColor(fPal.Panel);
  end;

  if Assigned(fOnCellColor) then
  begin
    fOnCellColor(Self, ACol, ARow, bg, fg);
    { A host tints text by status (red for an error, green for success) without
      knowing which background the cell ended up with. On the selected row that
      background is the accent blend, where a saturated red measures about
      1.8:1 - invisible, and on precisely the row being looked at.

      Rather than discard the colour, walk it towards Palette.Text until it is
      legible: that keeps an error looking red while guaranteeing it can be
      read. The loop terminates because Palette.Text is readable on every
      background this unit paints, and it is bounded regardless so a host that
      supplies an impossible pair cannot spin here. }
    Steps := 0;
    while (Steps < MAX_CONTRAST_STEPS) and
          (ContrastRatio(ColorToRGB(fg), ColorToRGB(bg)) < MIN_TEXT_CONTRAST) do
    begin
      fg := BlendColor(fg, TColor(fPal.Text), 0.3);
      Inc(Steps);
    end;
  end;

  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := bg;
  Canvas.FillRect(Rect);

  // palette separators, replacing the theme-coloured native grid lines
  Canvas.Pen.Color := line;
  Canvas.Pen.Width := 1;
  Canvas.MoveTo(Rect.Right - 1, Rect.Top);
  Canvas.LineTo(Rect.Right - 1, Rect.Bottom);
  Canvas.MoveTo(Rect.Left, Rect.Bottom - 1);
  Canvas.LineTo(Rect.Right, Rect.Bottom - 1);

  s := fGrid.Cells[ACol, ARow];

  if (ACol = fCheckColumn) and not IsFixed then
  begin
    { An EMPTY check cell means there is no row here - a grid always keeps at
      least one data row, so a list with no items still paints row 1. Drawing
      a box there would advertise a check box that clicking cannot toggle. }
    if s <> '' then
      DrawCheckMark(Canvas, Rect, s = fCheckedText);
    exit;
  end;

  if s = '' then
    exit;
  // DefaultDrawing is off, so the VCL no longer seeds Canvas.Font for us
  Canvas.Font.Assign(fGrid.Font);
  Canvas.Font.Color := fg;
  Canvas.Brush.Style := bsClear;
  x := Rect.Left + 4;
  y := (Rect.Top + Rect.Bottom - Canvas.TextHeight('Wg')) div 2;
  Canvas.TextRect(Rect, x, y, s);
  Canvas.Brush.Style := bsSolid;
end;

end.

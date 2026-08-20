/// generic dark/light UI palette + WCAG contrast math - UI-free, reusable.
// No VCL/LCL/project dependency: any project defines its own TDarkPalette
// values (or starts from DefaultPalette) and can unit-test readability with
// ContrastRatio, exactly like tests/theme/ui.theme.palette.tests.pas does.
unit ui.theme.palette;

interface

type
  /// a color in VCL TColor layout ($00BBGGRR) - assignment-compatible with TColor
  TDarkColor = integer;

  /// every color a themed UI paints with, for one (dark or light) theme
  TDarkPalette = record
    Bg: TDarkColor;         // form / spacer panels
    Panel: TDarkColor;      // bars, list backgrounds, menu bar
    EditBg: TDarkColor;     // edit fields, hot menu-bar items
    Text: TDarkColor;       // main text
    DimText: TDarkColor;    // secondary text
    Accent: TDarkColor;     // titles and section headers
    LogBg: TDarkColor;      // console/log background
    HeaderBg: TDarkColor;   // list-view column header background
    HeaderText: TDarkColor; // list-view column header caption
    HeaderSep: TDarkColor;  // list-view column header separator line
    Grid: TDarkColor;       // list-view grid lines (subtle, never white-on-dark)
    Border: TDarkColor;     // thin 1px control frames
    Good: TDarkColor;       // success
    Bad: TDarkColor;        // errors
    Warn: TDarkColor;       // transient states
  end;

/// a neutral, WCAG-AA-checked palette to start a project from
function DefaultPalette(Dark: boolean): TDarkPalette;

/// WCAG 2.x relative luminance of a $00BBGGRR color, in [0..1]
function RelativeLuminance(Color: TDarkColor): double;

/// WCAG 2.x contrast ratio between two colors, in [1..21]
// - AA readability: >= 4.5 for normal text, >= 3.0 for large/graphic elements
function ContrastRatio(A, B: TDarkColor): double;

implementation

uses
  math;

const
  DARK_PALETTE: TDarkPalette = (
    Bg:         $001B1B1B;
    Panel:      $00262626;
    EditBg:     $00323232;
    Text:       $00DCDCDC;
    DimText:    $00A0A0A0;
    Accent:     $00D6A24B;  // muted blue accent (BGR)
    LogBg:      $00141414;
    HeaderBg:   $002D2D2D;
    HeaderText: $00DCDCDC;
    HeaderSep:  $00454545;
    Grid:       $00404040;
    Border:     $00505050;
    Good:       $0060C878;
    Bad:        $004848E8;
    Warn:       $0030B0E8);

  LIGHT_PALETTE: TDarkPalette = (
    Bg:         $00F2F2F2;
    Panel:      $00E4E4E4;
    EditBg:     $00FFFFFF;
    Text:       $00202020;
    DimText:    $00606060;
    Accent:     $00A05A1E;  // darker blue so it stays readable on light
    LogBg:      $00FFFFFF;
    HeaderBg:   $00E4E4E4;
    HeaderText: $00202020;
    HeaderSep:  $00B0B0B0;
    Grid:       $00C8C8C8;
    Border:     $00ABABAB;
    Good:       $00389038;
    Bad:        $002828C8;
    Warn:       $000060B0);

function DefaultPalette(Dark: boolean): TDarkPalette;
begin
  if Dark then
    result := DARK_PALETTE
  else
    result := LIGHT_PALETTE;
end;

function RelativeLuminance(Color: TDarkColor): double;

  function Lin(c: integer): double;
  var
    s: double;
  begin
    s := (c and $FF) / 255.0;
    if s <= 0.03928 then
      result := s / 12.92
    else
      result := Power((s + 0.055) / 1.055, 2.4);
  end;

begin
  result := 0.2126 * Lin(Color) +         // R
            0.7152 * Lin(Color shr 8) +   // G
            0.0722 * Lin(Color shr 16);   // B
end;

function ContrastRatio(A, B: TDarkColor): double;
var
  la, lb, tmp: double;
begin
  la := RelativeLuminance(A);
  lb := RelativeLuminance(B);
  if la < lb then
  begin
    tmp := la;
    la := lb;
    lb := tmp;
  end;
  result := (la + 0.05) / (lb + 0.05);
end;

end.

// C interface to the layout core, for Swift. Units are points, as in layout.hpp.
#pragma once
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct { double w, h; } VPSize;
typedef struct { double x0, y0, x1, y1; } VPRect;
typedef struct { int page; double a, b, c, d, e, f; VPRect clip; } VPPlacement;
typedef struct { double x, y; bool vertical; const char* text; } VPLabel;
typedef struct VPLayout VPLayout;

// Both return a layout that must be freed. If vp_error is not NULL it has no sheets.
VPLayout* vp_nup(const VPSize* pages, int count, VPSize paper, int per_sheet, bool columns_first,
                 bool border);
// Uses the grid when target is zero.
VPLayout* vp_poster(const VPSize* pages, int count, VPSize paper, int cols, int rows, VPSize target,
                    double overlap);
void vp_free(VPLayout* layout);
const char* vp_error(const VPLayout* layout);

int vp_sheet_count(const VPLayout* layout);
int vp_page_count(const VPLayout* layout, int sheet);
VPPlacement vp_page(const VPLayout* layout, int sheet, int index);
int vp_line_count(const VPLayout* layout, int sheet);
VPRect vp_line(const VPLayout* layout, int sheet, int index);
int vp_label_count(const VPLayout* layout, int sheet);
VPLabel vp_label(const VPLayout* layout, int sheet, int index);  // text lives as long as layout

// A sheet turned by 180 degrees: point (x, y) moves to (w - x, h - y) of the returned size.
// This is not the paper size, because the printer's margins are uneven.
VPSize vp_half_turn(VPSize paper);

// Splits sides over sheets first...last (last = 0 means the end), with the G1910's reload
// behaviour. fronts and backs need room for (sides + 1) / 2 entries. Returns the sheet count,
// or -1 if the range is outside the document.
int vp_duplex(int sides, bool short_edge, int first, int last, int* fronts, int* backs,
              bool* rotate_backs);

#ifdef __cplusplus
}
#endif

/* Writes one A4 page as CUPS raster, laid out like the G1910 PPD asks for. */
#include <cups/raster.h>
#include <stdlib.h>
#include <string.h>

int main(void)
{
  enum { DPI = 600, W = 4792, H = 6817 }; /* 575 x 818 pt printable area */
  cups_page_header2_t h;
  memset(&h, 0, sizeof h);
  h.HWResolution[0] = h.HWResolution[1] = DPI;
  h.PageSize[0] = 595, h.PageSize[1] = 842;
  h.Margins[0] = 10, h.Margins[1] = 15;
  h.ImagingBoundingBox[0] = 10, h.ImagingBoundingBox[1] = 15;
  h.ImagingBoundingBox[2] = 585, h.ImagingBoundingBox[3] = 833;
  h.NumCopies = 1;
  h.cupsWidth = W, h.cupsHeight = H;
  h.cupsBitsPerColor = 8, h.cupsBitsPerPixel = 24, h.cupsBytesPerLine = W * 3;
  h.cupsColorSpace = CUPS_CSPACE_RGB, h.cupsNumColors = 3;
  strcpy(h.cupsPageSizeName, "A4");
  strcpy(h.MediaType, "Plain");

  cups_raster_t *r = cupsRasterOpen(1, CUPS_RASTER_WRITE);
  unsigned char *line = malloc(W * 3);
  if (!r || !line || !cupsRasterWriteHeader2(r, &h))
    return 1;
  for (int y = 0; y < H; y++) {
    memset(line, 255, W * 3);
    for (int x = 600; y >= 600 && y < 1800 && x < 4200; x++) /* red, green, blue, black */
      for (int c = 0; c < 3; c++)
        line[x * 3 + c] = (x - 600) / 900 == c ? 255 : 0;
    if (cupsRasterWritePixels(r, line, W * 3) != W * 3)
      return 1;
  }
  cupsRasterClose(r);
  return 0;
}

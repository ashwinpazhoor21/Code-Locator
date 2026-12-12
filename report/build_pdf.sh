#!/bin/sh
# Build REPORT.pdf from REPORT.md.
#
#     sh report/build_pdf.sh
#
# Needs pandoc (https://pandoc.org) and tectonic (https://tectonic-typesetting.github.io).
# The fonts default to ones that ship with macOS; override them on other systems, e.g.
#     MAINFONT="TeX Gyre Pagella" MONOFONT="DejaVu Sans Mono" sh report/build_pdf.sh
set -e
cd "$(dirname "$0")"
"${PANDOC:-pandoc}" REPORT.md -f gfm+smart -o REPORT.pdf \
  --pdf-engine=tectonic --shift-heading-level-by=-1 \
  -V geometry:margin=1in -V fontsize=10pt -V linestretch=1.08 \
  -V mainfont="${MAINFONT:-Palatino}" -V monofont="${MONOFONT:-Menlo}" -V monofontoptions="Scale=0.8" \
  -V colorlinks=true -V linkcolor=black -V urlcolor=NavyBlue \
  -H pdf-header.tex --syntax-highlighting=tango
echo "wrote report/REPORT.pdf"

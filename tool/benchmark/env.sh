# Source from Git Bash: puts the benchmark reference tools on PATH.
POP=$(ls -d "$LOCALAPPDATA"/Microsoft/WinGet/Packages/oschwartz10612.Poppler*/poppler-*/Library/bin 2>/dev/null | head -1)
export PATH="/c/Program Files/gs/gs10.08.0/bin:/c/Program Files/qpdf 12.4.2/bin:$POP:/c/Program Files/Tesseract-OCR:/c/Program Files/ImageMagick-7.1.2-Q16-HDRI:$LOCALAPPDATA/Programs/ExifTool:/c/libjpeg-turbo64/bin:$PATH"
export PY="python -P"

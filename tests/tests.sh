#!/bin/sh

fail() {
	echo $*
	exit 1
}

run() {
	name=$1
	shift
	printf "Running test $name ..."
	"$@" || fail "Failed to run '$name'"
	printf "\n"
}

run_fail() {
	name=$1
	shift
	"$@"
	if [ $? -eq 0 ] ; then
		fail "Successfully ran '$name' (expected failure)"
	fi
}

# Run the test program
run "valgrind" valgrind -q --leak-check=full --error-exitcode=1 ./testprog

run "pdftotext" pdftotext -layout output.pdf
run "pdftk" pdftk output.pdf dump_data output output.pdftk
run "pdftotext_encrypted" pdftotext -layout -upw secret output_encrypted.pdf output_encrypted.txt

# The encrypted output must be valid, standards compliant PDF: qpdf has to
# open it with no errors or warnings, and agree that it is AES-256 (AESv3)
# using the PDF 2.0 standard security handler (R = 6)
run "qpdf check encrypted" sh -c "qpdf --check --password=secret output_encrypted.pdf > output_encrypted.qpdf"
run "check encryption revision" grep -q "^R = 6$" output_encrypted.qpdf
run "check stream encryption" grep -q "^stream encryption method: AESv3$" output_encrypted.qpdf
run "check string encryption" grep -q "^string encryption method: AESv3$" output_encrypted.qpdf
run "check user password" grep -q "^Supplied password is user password$" output_encrypted.qpdf
run "check owner password" grep -q "^Supplied password is owner password$" output_encrypted.qpdf
run "qpdf check encrypted nopw" sh -c "qpdf --check output_encrypted_nopw.pdf > /dev/null"
# Exits with 0 only if the file cannot be opened with the password given
run "check password is required" qpdf --requires-password output_encrypted.pdf
run "check wrong password is rejected" qpdf --requires-password --password=wrong output_encrypted.pdf

# Decrypting with qpdf must give back exactly what is in the plain output:
# every string and stream, byte for byte. Both are rewritten by qpdf, so
# that they are laid out the same way. Only the trailer may differ, as it
# holds each file's own /ID
QPDF_REWRITE="--static-id --stream-data=preserve --force-version=1.7.8"
same_content() {
	grep -a -v "^trailer" "$1" > output_compare.pdf
	grep -a -v "^trailer" "$2" | cmp output_compare.pdf -
}
run "qpdf rewrite plain" qpdf $QPDF_REWRITE output.pdf output_rewritten.pdf
run "qpdf decrypt" qpdf $QPDF_REWRITE --decrypt --password=secret output_encrypted.pdf output_decrypted.pdf
run "check decrypted content" same_content output_rewritten.pdf output_decrypted.pdf

# A different reader (poppler) must get the same text out of it too
run "check encrypted text" cmp output.txt output_encrypted.txt

# Produces output.ppm
run "pdfppm-p4" pdftoppm -f 4 -l 4 -singlefile output.pdf output

# The polygon after the transparent text on page 1 must be opaque
run "check alpha" sh -c "pdftoppm -r 72 -f 1 -l 1 -x 410 -y 392 -W 1 -H 1 output.pdf | tail -c 3 | od -An -tu1 | grep -q '255 *119 *119'"
# The lines of rotated text must rotate together
run "check rotated wrap" grep -a -q " 410.000000 610.000000 Tm" output.pdf
# bbcode must not replace the Symbol font with Helvetica
run_fail "check bbcode font" grep -a -q "/BaseFont /Helvetica" output_encrypted_nopw.pdf

# Check for various output strings
run "check utf8 characters" grep -q "Special characters: €ÜŽžŠšÁáüöäÄÜÖß" output.txt
run "check utf8 characters encrypted" grep -q "Special characters: €ÜŽžŠšÁáüöäÄÜÖß" output_encrypted.txt
run "check special characters" grep -q "( ) < > \[ \] { } / %" output.txt
run_fail "check for line wrapping" grep -q "This is a great big long string that I hope will wrap properly around several lines." output.txt

# Check barcodes on page 4 as per main.c
run "zbar extract" zbarimg --quiet output.ppm > output-barcodes.txt
run "check barcode EAN-8" grep -q "EAN-8:95012346" output-barcodes.txt
run "check barcode UPCE" grep -q "EAN-13:0012345000058" output-barcodes.txt
run "check barcode EAN13" grep -q "EAN-13:4003994155486" output-barcodes.txt
run "check barcode UPC-A" grep -q "EAN-13:0003994155480" output-barcodes.txt
run "check barcode Code 128" grep -q "CODE-128:Code128" output-barcodes.txt
run "check barcode CODE 39" grep -q "CODE-39:CODE39" output-barcodes.txt
run "check barcode QR" grep -q "QR-Code:https://github.com/AndreRenaud/PDFGen" output-barcodes.txt

# Check for pdftk meta data
run "check page count" grep -q "NumberOfPages: 6$" output.pdftk
run "check bookmarks" grep -q "BookmarkTitle: First page$" output.pdftk
run "check for subject" grep -q "InfoValue: My subject$" output.pdftk

# Run it again in a different locale
export LC_ALL=fr_FR
run "locale" ./testprog
run "pdftotext locale" pdftotext -layout output.pdf
run "check locale text" grep -q "This is a great big long string" output.txt

echo "Tests completed successfully"

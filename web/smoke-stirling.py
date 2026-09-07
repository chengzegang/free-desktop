#!/usr/bin/env python3
"""Verify actual Stirling PDF merge and Office conversion outputs in the image."""

import argparse
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile


def one_page_pdf(destination, marker):
    """Build a valid one-page text fixture using only the Python standard library."""
    stream = f"BT /F1 18 Tf 72 720 Td ({marker}) Tj ET\n".encode("ascii")
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        b"<< /Length " + str(len(stream)).encode() + b" >>\nstream\n" + stream + b"endstream",
    ]
    output = bytearray(b"%PDF-1.4\n")
    offsets = [0]
    for index, body in enumerate(objects, start=1):
        offsets.append(len(output))
        output.extend(f"{index} 0 obj\n".encode() + body + b"\nendobj\n")
    xref_offset = len(output)
    output.extend(f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode())
    for offset in offsets[1:]:
        output.extend(f"{offset:010} 00000 n \n".encode())
    output.extend(f"trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n{xref_offset}\n%%EOF\n".encode())
    destination.write_bytes(output)


def docx_file(destination, marker):
    """Create a minimal real DOCX to exercise the LibreOffice/UNO conversion path."""
    with zipfile.ZipFile(destination, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("[Content_Types].xml", '''<?xml version="1.0" encoding="UTF-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>''')
        archive.writestr("_rels/.rels", '''<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>''')
        archive.writestr("word/document.xml", f'''<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>{marker}</w:t></w:r></w:p><w:sectPr/></w:body></w:document>''')


def pdf_text(path, expected_pages):
    if not path.read_bytes().startswith(b"%PDF-"):
        raise AssertionError(f"Response is not a PDF: {path}")
    info = subprocess.check_output(["pdfinfo", str(path)], text=True)
    match = re.search(r"^Pages:\s+(\d+)\s*$", info, flags=re.MULTILINE)
    assert match and int(match.group(1)) == expected_pages, info
    return subprocess.check_output(["pdftotext", str(path), "-"], text=True)


def post(base_url, endpoint, destination, files, extra=()):
    command = ["curl", "--fail-with-body", "--silent", "--show-error", "--max-time", "150"]
    for path in files:
        command += ["-F", f"fileInput=@{path}"]
    for field in extra:
        command += ["-F", field]
    command += [base_url.rstrip("/") + endpoint, "-o", str(destination)]
    subprocess.run(command, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-url", default="http://127.0.0.1:8080")
    parser.add_argument("--already-running", action="store_true")
    args = parser.parse_args()
    started = False
    try:
        if not args.already_running:
            status = subprocess.check_output(["free-desktop-web", "status", "stirling"], text=True)
            if "stirling: running" not in status:
                started = True
                subprocess.run(["free-desktop-web", "start", "stirling"], check=True)
        with tempfile.TemporaryDirectory(prefix="free-desktop-pdf-smoke-") as scratch:
            root = Path(scratch)
            first, second = root / "first.pdf", root / "second.pdf"
            one_page_pdf(first, "FREE_DESKTOP_MERGE_FIRST")
            one_page_pdf(second, "FREE_DESKTOP_MERGE_SECOND")
            merged = root / "merged.pdf"
            post(args.base_url, "/api/v1/general/merge-pdfs", merged, [first, second], ["sortType=orderProvided"])
            text = pdf_text(merged, 2)
            assert "FREE_DESKTOP_MERGE_FIRST" in text and "FREE_DESKTOP_MERGE_SECOND" in text, text
            print("STIRLING_MERGE=PASS (2 pages and both text markers)")

            document, converted = root / "source.docx", root / "converted.pdf"
            docx_file(document, "FREE_DESKTOP_DOCX_CONVERSION")
            post(args.base_url, "/api/v1/convert/file/pdf", converted, [document])
            text = pdf_text(converted, 1)
            assert "FREE_DESKTOP_DOCX_CONVERSION" in text, text
            print("STIRLING_DOCX_CONVERSION=PASS (real DOCX, 1 PDF page and expected text)")
            print("STIRLING_FUNCTIONAL_SMOKE=PASS")
    finally:
        if started:
            subprocess.run(["free-desktop-web", "stop", "stirling"], check=True)


if __name__ == "__main__":
    main()

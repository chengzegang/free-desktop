#!/usr/bin/env python3
"""Localize the pinned drawDB source while retaining an auditable source offer."""

import argparse
from pathlib import Path
import re
import shutil


def replace_once(text, original, replacement):
    """Fail when upstream changes instead of silently shipping a partial patch."""
    if text.count(original) != 1:
        raise ValueError(f"Expected one occurrence of {original!r}")
    return text.replace(original, replacement, 1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("assets", type=Path)
    args = parser.parse_args()
    source = args.source.resolve(strict=True)
    modules = args.assets.resolve(strict=True) / "node_modules"
    public = source / "public" / "vendor"
    public.mkdir(parents=True, exist_ok=True)
    for name, origin in {
        "bootstrap-icons": modules / "bootstrap-icons" / "font",
        "fontawesome": modules / "@fortawesome" / "fontawesome-free",
        "monaco": source / "node_modules" / "monaco-editor" / "min",
    }.items():
        shutil.copytree(origin, public / name, dirs_exist_ok=True)

    main_file = source / "src" / "main.jsx"
    main_text = main_file.read_text()
    main_text = replace_once(main_text, 'import { Analytics } from "@vercel/analytics/react";\n', '')
    main_text = replace_once(main_text, '    <Analytics />\n', '')
    main_text = (
        '// Free Desktop 2026-09-07: load Monaco from the local image.\n'
        'import { loader } from "@monaco-editor/react";\n'
        'loader.config({ paths: { vs: "/vendor/monaco/vs" } });\n' + main_text
    )
    main_file.write_text(main_text)

    html_file = source / "index.html"
    html_text = html_file.read_text()
    pattern = r'<link\s+rel="stylesheet"\s+href="https://(?:cdn\.jsdelivr\.net|cdnjs\.cloudflare\.com)/[^>]+/>'
    html_text, replaced = re.subn(pattern, '', html_text, flags=re.DOTALL)
    if replaced != 2:
        raise ValueError(f"Expected two external icon stylesheets, got {replaced}")
    html_text = replace_once(html_text, '</head>', '''  <!-- Free Desktop: local icon fonts; no CDN required. -->
    <link rel="stylesheet" href="/vendor/bootstrap-icons/bootstrap-icons.css" />
    <link rel="stylesheet" href="/vendor/fontawesome/css/all.min.css" />
  </head>''')
    html_text = replace_once(html_text, '</body>', '''  <a href="/free-desktop-source.tar.gz" title="Corresponding source, modifications and license"
      style="position:fixed;bottom:2px;left:4px;z-index:9999;background:#fff;color:#334155;font:10px sans-serif;padding:2px 5px;border-radius:3px">Source · AGPL-3.0</a>
  </body>''')
    html_file.write_text(html_text)

    # The editor works locally; omit landing-page network-only social widgets.
    landing = source / "src" / "pages" / "LandingPage.jsx"
    text = replace_once(landing.read_text(), '    fetchStats();', '    // Free Desktop: no background request to the hosted statistics service.')
    text = re.sub(r'<Tweet id="[0-9]+" />', '{/* Free Desktop: remote social embed omitted. */}', text)
    landing.write_text(text)
    (source / "FREE-DESKTOP-MODIFICATIONS.md").write_text(
        '# Free Desktop local build (2026-09-07)\n\n'
        'Upstream: https://github.com/drawdb-io/drawdb/tree/'
        '95cc92ec0f35d30ad2d18eb8480b7ae6df780df8\n\n'
        'Retains upstream AGPL-3.0. Monaco and icon fonts are served locally; '
        'Vercel analytics, landing-page statistics calls and remote social embeds '
        'are disabled. A source download link is added to the UI. '
        'Remote sharing requires a separately configured drawDB server.\n'
    )


if __name__ == "__main__":
    main()

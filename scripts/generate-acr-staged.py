#!/usr/bin/env python3
"""Derive three reviewable ACR Dockerfiles without editing the canonical file.

Use --check to reject generated-file drift. This script only reads source and
writes explicitly selected local artifacts; it never invokes Docker or a cloud API.
"""
import argparse
import difflib
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

SYNTAX = '# syntax=docker/dockerfile:1\n'
VENDOR = '# Keep installers in separate layers so an application update can reuse the\n'
UNITY = 'FROM desktop-apps AS unity-apps\n'
EXPECTED_STAGES = ['desktop-base', 'languages', 'vendor-apps', 'desktop-apps',
                   'unity-apps', 'web-apps', 'free-desktop']
STAGE_LABEL = 'io.free-desktop.build.stage'
PARENT_LABEL = 'io.free-desktop.build.parent'


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def instructions(text):
    """Join the canonical file's backslash continuations without running them."""
    result, pending = [], ''
    for line in text.splitlines():
        if not pending and (not line.strip() or line.lstrip().startswith('#')):
            continue
        pending += line[:-1] + ' ' if line.endswith('\\') else line
        if not line.endswith('\\'):
            match = re.match(r'^([A-Z]+)\s+(.*)$', pending)
            if not match:
                raise ValueError('Unrecognized Dockerfile instruction: ' + pending)
            result.append((match.group(1), match.group(2)))
            pending = ''
    if pending:
        raise ValueError('Unfinished Dockerfile continuation')
    return result


def parent_prefix(argument, stage):
    # Global ARG selects FROM; the stage-local ARG makes the same value available
    # to RUN and inherited child stages. A tag-only input must not produce output.
    return (SYNTAX + '# Generated checkpoint; use only a verified published parent digest.\n'
            + 'ARG ' + argument + '\n'
            + 'FROM ${' + argument + '} AS ' + stage + '\n'
            + 'ARG ' + argument + '\n'
            + '# SHELL, USER, WORKDIR, PATH and ENV are inherited from that image.\n'
            + 'RUN [[ "${' + argument + '}" =~ ^[^[:space:]@]+/[^[:space:]@]+@sha256:[0-9a-f]{64}$ ]] \\\n'
            + "    || { echo '" + argument + " must be a full image reference pinned by sha256 digest.' >&2; exit 2; }\n\n")


def derive(source):
    raw = source.read_bytes()
    text = raw.decode('utf-8')
    if '\r' in text or not text.startswith(SYNTAX):
        raise ValueError('Expected the canonical LF Dockerfile and syntax directive')
    stages = re.findall(r'^FROM \S+ AS ([a-z-]+)$', text, re.M)
    if stages != EXPECTED_STAGES:
        raise ValueError('Canonical stage boundaries changed; review before regenerating')
    if text.count(VENDOR) != 1 or text.count(UNITY) != 1:
        raise ValueError('Canonical split markers changed or are not unique')
    # The source fragments stay byte-for-byte intact, including original RUN/COPY.
    vendor_at, unity_at = text.index(VENDOR), text.index(UNITY)
    chunks = [text[:vendor_at], text[vendor_at:unity_at], text[unity_at:]]
    metadata_at = text.index('ARG SOURCE_REVISION=unknown\n', unity_at)
    metadata_end = text.index('COPY config/desktop/', metadata_at)
    metadata = text[metadata_at:metadata_end]
    if not metadata.startswith('ARG SOURCE_REVISION=unknown\nARG IMAGE_VERSION=dev\nLABEL '):
        raise ValueError('Canonical release metadata block changed')

    # These are persisted Docker image settings, not ARG values. They must remain
    # in the canonical base/languages stages for the boundary contract to hold.
    inherited = [
        'SHELL ["/bin/bash", "-euo", "pipefail", "-c"]', 'USER 0:0',
        'WORKDIR /workspace', 'APT_MIRROR=${APT_MIRROR}',
        'APT_SECURITY_MIRROR=${APT_SECURITY_MIRROR}', 'NPM_REGISTRY=${NPM_REGISTRY}',
        'PIP_INDEX_URL=${PIP_INDEX_URL}', 'HOME=/root USER=root DISPLAY=:0',
        'NPM_CONFIG_USERCONFIG=/root/.npmrc',
        'ENV RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo',
        'PATH=/opt/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/games',
    ]
    if not all(setting in chunks[0] for setting in inherited):
        raise ValueError('A required persisted parent configuration changed')

    files = {
        'Dockerfile.base': chunks[0] + '# Metadata for the independently published base checkpoint.\n'
            + metadata + 'LABEL ' + STAGE_LABEL + '="base"\n',
        'Dockerfile.desktop': parent_prefix('BASE_IMAGE', 'languages') + chunks[1]
            + '# ARG metadata does not cross an image boundary; declare it again.\n'
            + metadata + 'LABEL ' + STAGE_LABEL + '="desktop" \\\n'
            + '    ' + PARENT_LABEL + '="${BASE_IMAGE}"\n',
        'Dockerfile.full': parent_prefix('DESKTOP_IMAGE', 'desktop-apps') + chunks[2]
            + '\n# Override inherited checkpoint labels on the complete runtime image.\n'
            + 'LABEL ' + STAGE_LABEL + '="full" \\\n'
            + '    ' + PARENT_LABEL + '="${DESKTOP_IMAGE}"\n',
    }

    # Compare installation instructions independently of added labels/parent guards.
    source_build = [(op, value) for op, value in instructions(text) if op in ('RUN', 'COPY')]
    sliced_build = [(op, value) for chunk in chunks for op, value in instructions(chunk)
                    if op in ('RUN', 'COPY')]
    if source_build != sliced_build:
        raise ValueError('Split lost, duplicated or reordered RUN/COPY instructions')
    generated_build, guards = [], []
    for content in files.values():
        for op, value in instructions(content):
            if op not in ('RUN', 'COPY'):
                continue
            if op == 'RUN' and (value.startswith('[[ "${BASE_IMAGE}" =~')
                                or value.startswith('[[ "${DESKTOP_IMAGE}" =~')):
                guards.append(value)
            else:
                generated_build.append((op, value))
    if generated_build != source_build or len(guards) != 2:
        raise ValueError('Generated build instructions differ from the canonical source')
    run_count = 0
    for name, content in files.items():
        for op, value in instructions(content):
            if op != 'RUN':
                continue
            # BuildKit mount options precede the shell command and are not shell.
            command = re.sub(r'^(?:--mount=\S+\s+)*', '', value)
            checked = subprocess.run(['bash', '-n'], input=command, text=True,
                                     capture_output=True, check=False)
            if checked.returncode:
                raise ValueError(name + ' RUN syntax: ' + checked.stderr.strip())
            run_count += 1

    manifest = {
        'canonical_dockerfile_sha256': sha256(raw),
        'files': {name: sha256(value.encode()) for name, value in files.items()},
        'preserved_source_stage_order': stages,
        'source_fragment_sha256': {name: sha256(chunk.encode()) for name, chunk in
                                   zip(('base', 'desktop', 'full'), chunks)},
        'preserved_run_count': sum(op == 'RUN' for op, _ in source_build),
        'preserved_copy_count': sum(op == 'COPY' for op, _ in source_build),
        'generated_build_instructions_match_source': True,
        'added_parent_digest_guard_runs': 2,
        'shell_syntax_checked_runs': run_count,
        'parent_arguments': {'Dockerfile.desktop': 'BASE_IMAGE',
                             'Dockerfile.full': 'DESKTOP_IMAGE'},
        'extra_legacy_arguments_required': [],
        'required_publication_arguments': ['SOURCE_REVISION', 'IMAGE_VERSION'],
        'build_or_runtime_executed': False,
    }
    return files, manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-dockerfile', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    files, manifest = derive(args.source_dockerfile)
    artifacts = dict(files)
    artifacts['acr-staged-manifest.json'] = json.dumps(manifest, indent=2, ensure_ascii=False) + '\n'
    if args.check:
        for name, expected in artifacts.items():
            path = args.output_dir / name
            actual = path.read_text() if path.is_file() else ''
            if actual != expected:
                diff = ''.join(difflib.unified_diff(actual.splitlines(True),
                               expected.splitlines(True), fromfile=str(path),
                               tofile=name + ' (generated)'))
                raise ValueError('Generated artifact drift: ' + name + '\n' + diff)
    else:
        args.output_dir.mkdir(parents=True, exist_ok=True)
        for name, content in artifacts.items():
            (args.output_dir / name).write_text(content)
    print(json.dumps({'status': 'STATIC_CHECK_PASS' if args.check else 'GENERATED',
                      **manifest}, indent=2, ensure_ascii=False))


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)

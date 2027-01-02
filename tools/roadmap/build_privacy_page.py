#!/usr/bin/env python3
"""The privacy policy as one public web page, made from the policy itself.

`publish_pages.sh` puts it beside the roadmap at every push to master, so the page is never a copy that somebody has to
remember. Everything from the line `## Not part of the policy` on stays out of it.

    python3 tools/roadmap/build_privacy_page.py --out <folder>
"""
import argparse
import html
import re
from pathlib import Path

POLICY = 'docs/product/2026-12-22-privacy-policy.md'
PAGE = 'privacy.html'
NOTES = '\n---\n\n## Not part of the policy'

STYLE = '''
:root { color-scheme: light dark; --ink: #241c17; --soft: #6a5a4e; --paper: #fbf7f0; --line: #d9cbb8; --link: #8a3f12; }
@media (prefers-color-scheme: dark) { :root { --ink: #efe6da; --soft: #b7a795; --paper: #17120f; --line: #43372d; --link: #f0a868; } }
body { margin: 0; background: var(--paper); color: var(--ink); font: 17px/1.6 -apple-system, "Segoe UI", Roboto, sans-serif; }
main { max-width: 42rem; margin: 0 auto; padding: 2.5rem 1.25rem 5rem; }
h1 { font-size: 2rem; line-height: 1.2; margin: 0 0 1rem; }
h2 { font-size: 1.35rem; margin: 2.75rem 0 .75rem; padding-top: 1.25rem; border-top: 1px solid var(--line); }
a { color: var(--link); } li { margin: .4rem 0; } ul, ol { padding-left: 1.3rem; }
.wide { overflow-x: auto; } table { border-collapse: collapse; min-width: 34rem; font-size: .95rem; }
th, td { text-align: left; vertical-align: top; padding: .6rem .75rem; border-bottom: 1px solid var(--line); } th { color: var(--soft); }
'''


def slug(words):
    return re.sub(r'\s', '-', re.sub(r'[^\w\s-]', '', words.lower()).strip())


def inline(words):
    words = html.escape(words, quote=False)
    words = re.sub(r'&lt;(https?://[^\s&]+)&gt;', r'<a href="\1">\1</a>', words)
    words = re.sub(r'\[([^\]]+)\]\(([^)\s]+)\)', r'<a href="\2">\1</a>', words)
    words = re.sub(r'`([^`]+)`', r'<code>\1</code>', words)
    words = re.sub(r'\*\*(.+?)\*\*', r'<strong>\1</strong>', words)
    return re.sub(r'(?<![\w*])\*([^*]+)\*(?![\w*])', r'<em>\1</em>', words)


def block(lines):
    first = lines[0]
    if heading := re.match(r'(#{1,3}) (.+)', first):
        level, words = len(heading[1]), heading[2]
        return f'<h{level} id="{slug(words)}">{inline(words)}</h{level}>' + (block(lines[1:]) if lines[1:] else '')
    if first.startswith('|'):
        rows = [[inline(cell.strip()) for cell in line.strip().strip('|').split('|')] for line in lines]
        head = ''.join(f'<th>{cell}</th>' for cell in rows[0])
        body = ''.join('<tr>' + ''.join(f'<td>{cell}</td>' for cell in row) + '</tr>' for row in rows[2:])
        return f'<div class="wide"><table><thead><tr>{head}</tr></thead><tbody>{body}</tbody></table></div>'
    if first.startswith('- '):
        items = []
        for line in lines:
            if line.startswith('- '):
                items.append(line[2:])
            else:
                items[-1] += ' ' + line.strip()
        return '<ul>' + ''.join(f'<li>{inline(item)}</li>' for item in items) + '</ul>'
    # A list may follow its own sentence without an empty line between them.
    at = next((i for i, line in enumerate(lines) if line.startswith('- ')), None)
    words = ' '.join(line.strip() for line in lines[:at])
    return f'<p>{inline(words)}</p>' + (block(lines[at:]) if at else '')


def page(text):
    policy, found, _ = text.partition(NOTES)
    if not found:
        raise SystemExit(f'build_privacy_page: {POLICY} no longer has its "Not part of the policy" line. '
                         'Say where the policy ends before it is published.')
    blocks = [part.splitlines() for part in re.split(r'\n\s*\n', policy.strip())]
    body = '\n'.join(block(lines) for lines in blocks)
    places = set(re.findall(r'id="([^"]+)"', body))
    for link in re.findall(r'href="([^"]+)"', body):
        if not link.startswith('https://') and link[1:] not in places:
            raise SystemExit(f'build_privacy_page: a link to {link} goes nowhere on a page by itself')
    title = re.search(r'<h1[^>]*>(.*?)</h1>', body)[1]
    return ('<!DOCTYPE html>\n<html lang="en-GB">\n<head>\n<meta charset="utf-8">\n'
            '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
            f'<title>{title}</title>\n<style>{STYLE}</style>\n</head>\n<body>\n<main>\n{body}\n</main>\n</body>\n</html>\n')


def main():
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[2])
    options.add_argument('--out', type=Path, required=True)
    chosen = options.parse_args()
    chosen.out.mkdir(parents=True, exist_ok=True)
    (chosen.out / PAGE).write_text(page((chosen.root / POLICY).read_text(encoding='utf-8')), encoding='utf-8')
    print(chosen.out / PAGE)


if __name__ == '__main__':
    main()

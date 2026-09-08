"""The inspection gallery links actual local evidence, not simulated controls."""
from html.parser import HTMLParser
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[3]
PAGE = ROOT / 'design/authoring/2026-09-08-lower-muscles/index.html'


class Elements(HTMLParser):
    def __init__(self):
        super().__init__()
        self.elements = []

    def handle_starttag(self, tag, attrs):
        self.elements.append((tag, dict(attrs)))


def test_gallery_has_four_labelled_actual_comparisons():
    parser = Elements()
    parser.feed(PAGE.read_text())
    figures = [attrs for tag, attrs in parser.elements if tag == 'figure']
    assert [attrs['id'] for attrs in figures] == ['calves', 'quads', 'hamstrings', 'glutes']
    images = [attrs for tag, attrs in parser.elements if tag == 'img']
    assert [attrs['src'] for attrs in images] == [attrs['id'] + '.png' for attrs in figures]
    assert all(attrs.get('alt') and attrs['width'] == '1600' and attrs['height'] == '1100'
               for attrs in images)


def test_gallery_is_offline_and_all_targets_exist():
    parser = Elements()
    parser.feed(PAGE.read_text())
    ids = {attrs['id'] for _, attrs in parser.elements if 'id' in attrs}
    for _, attrs in parser.elements:
        for key in ('src', 'href'):
            if key not in attrs:
                continue
            value = attrs[key]
            assert not re.match(r'^(?:[a-z]+:|//)', value, re.I)
            if value.startswith('#'):
                assert value[1:] in ids
            else:
                assert (PAGE.parent / value).is_file()
    assert not any(tag in {'script', 'video', 'input'} for tag, _ in parser.elements)
    assert 'not yet connected to the app' in PAGE.read_text()

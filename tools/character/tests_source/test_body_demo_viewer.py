"""Offline player controls: exercise the page's actual JS without browser deps.

These checks cover control logic and markup, not decoding or visual approval.
The movie decoder has its own AVFoundation receipt in the authoring directory.
"""
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import shutil
import subprocess

import pytest


ROOT = Path(__file__).resolve().parents[3]
VIEWERS = [ROOT / 'design/authoring' / name / 'index.html' for name in
           ('2026-09-08-body-demo', '2026-09-08-hero-motion')]


@pytest.fixture(params=VIEWERS, ids=lambda path: path.parent.name)
def viewer(request):
    return request.param


class Elements(HTMLParser):
    def __init__(self):
        super().__init__()
        self.elements = []

    def handle_starttag(self, tag, attrs):
        self.elements.append((tag, dict(attrs)))


def test_viewer_is_offline_and_requires_deliberate_playback(viewer):
    parser = Elements()
    parser.feed(viewer.read_text())
    video = next(attrs for tag, attrs in parser.elements if tag == 'video')
    assert {'controls', 'playsinline', 'aria-label', 'aria-describedby'} <= video.keys()
    assert 'autoplay' not in video and 'loop' not in video
    assert video['preload'] == 'metadata'
    assert video['poster'] == 'poster.png'
    links = [value for _, attrs in parser.elements for key, value in attrs.items()
             if key in {'href', 'src'}]
    assert 'body-demo.mp4' in links
    assert all(not re.match(r'^(?:[a-z]+:|//)', value, re.I) for value in links)
    buttons = [attrs for tag, attrs in parser.elements if tag == 'button']
    assert len(buttons) == 4
    assert all(a.get('type') == 'button' and a.get('aria-controls') == 'reel'
               and 'disabled' in a for a in buttons)
    assert [float(a['data-start']) for a in buttons if 'data-start' in a] == [0, 6, 12]
    assert '<noscript>' in viewer.read_text()


HARNESS = r"""
const assert = require('node:assert/strict');
const vm = require('node:vm');
class Element extends EventTarget {
  constructor(dataset = {}) { super(); this.dataset = dataset; this.attributes = {}; this.disabled = true; }
  setAttribute(name, value) { this.attributes[name] = value; }
  click() { this.dispatchEvent(new Event('click')); }
}
const source = new Element();
const reel = new Element();
Object.assign(reel, {
  readyState: 0, currentTime: 0, ended: false, playCalls: 0,
  play() { this.playCalls++; return Promise.resolve(); },
  load() { throw new Error('Chapter controls must not restart metadata loading'); },
  querySelector(selector) { assert.equal(selector, 'source'); return source; },
});
const status = new Element();
const replay = new Element();
const chapters = [new Element({start:'0', end:'6'}), new Element({start:'6', end:'12'}), new Element({start:'12', end:'21'})];
const document = {
  getElementById(id) { return {reel, status, replay}[id]; },
  querySelectorAll(selector) { assert.equal(selector, '[data-start]'); return chapters; },
};
const emit = name => reel.dispatchEvent(new Event(name));
const flush = () => new Promise(resolve => setImmediate(resolve));
const current = () => chapters.map(button => button.attributes['aria-current']);
vm.runInNewContext(PAGE_SCRIPT, {document, Promise, Number, String});
"""


SCENARIOS = {
    'no_autoplay_and_controls_enabled': r"""
      assert.equal(reel.playCalls, 0);
      assert([...chapters, replay].every(button => !button.disabled));
    """,
    'latest_chapter_wins_before_metadata': r"""
      chapters[1].click(); chapters[2].click();
      assert.equal(reel.playCalls, 2); // Called inside each activation, before metadata.
      reel.readyState = 1; emit('loadedmetadata'); await flush();
      assert.equal(reel.currentTime, 12);
      assert.deepEqual(current(), ['false', 'false', 'true']);
      assert.match(status.textContent, /^Playing/);
    """,
    'replay_seeks_zero_from_end': r"""
      reel.readyState = 1; reel.currentTime = 21; reel.ended = true; emit('ended');
      assert.deepEqual(current(), ['false', 'false', 'true']);
      assert.match(status.textContent, /^End of study/);
      replay.click(); reel.ended = false; await flush();
      assert.equal(reel.currentTime, 0);
      assert.deepEqual(current(), ['true', 'false', 'false']);
    """,
    'native_seeking_updates_current_chapter': r"""
      for (const [time, expected] of [[0, 0], [5.999, 0], [6, 1], [11.999, 1], [12, 2], [20.9, 2]]) {
        reel.currentTime = time; emit('timeupdate');
        assert.deepEqual(current(), chapters.map((_, index) => String(index === expected)));
      }
    """,
    'rejected_playback_has_native_fallback': r"""
      reel.readyState = 1;
      reel.play = () => Promise.reject(new Error('Gesture policy'));
      chapters[1].click(); await flush();
      assert.equal(reel.currentTime, 6);
      assert.match(status.textContent, /Press play.*Open the movie/);
    """,
    'older_rejection_cannot_replace_new_playback_status': r"""
      let rejectFirst;
      reel.play = () => new Promise((_, reject) => { rejectFirst = reject; });
      chapters[0].click();
      reel.play = () => Promise.resolve(); chapters[2].click();
      reel.readyState = 1; emit('loadedmetadata'); await flush();
      rejectFirst(new Error('Aborted old request')); await flush();
      assert.equal(reel.currentTime, 12);
      assert.match(status.textContent, /^Playing/);
    """,
    'source_error_is_visible_and_cancels_pending_play_status': r"""
      let resolvePlay;
      reel.play = () => new Promise(resolve => { resolvePlay = resolve; });
      chapters[1].click(); source.dispatchEvent(new Event('error'));
      resolvePlay(); await flush();
      assert.match(status.textContent, /movie could not load/);
      reel.readyState = 1; emit('loadedmetadata');
      assert.equal(reel.currentTime, 0);
    """,
    'native_pause_and_play_report_status': r"""
      emit('playing'); assert.match(status.textContent, /^Playing/);
      emit('pause'); assert.match(status.textContent, /^Paused/);
      emit('error'); assert.match(status.textContent, /movie could not load/);
    """,
}


@pytest.mark.parametrize('scenario', SCENARIOS)
def test_actual_viewer_control_script(scenario, viewer):
    node = shutil.which('node')
    if node is None:
        pytest.skip('Node is optional for the offline viewer control harness')
    scripts = re.findall(r'<script>(.*?)</script>', viewer.read_text(), re.S)
    assert len(scripts) == 1
    code = 'const PAGE_SCRIPT = ' + json.dumps(scripts[0]) + ';\n' + HARNESS
    code += '\n(async () => {\n' + SCENARIOS[scenario] + '\n})().catch(error => { console.error(error); process.exitCode = 1; });'
    result = subprocess.run([node, '-e', code], text=True, capture_output=True, timeout=10)
    assert result.returncode == 0, result.stderr

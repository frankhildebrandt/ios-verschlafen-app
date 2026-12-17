import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { test } from 'node:test';
import { example } from '../src/snooze.mjs';

const root = new URL('https://frankhildebrandt.github.io/ios-verschlafen-app/');
const filenames = ['', 'support/', 'datenschutz/'];
const read = file => readFileSync('dist/' + file, 'utf8');
for (const page of filenames) {
  test('Public links, media and metadata at /' + page, () => {
    const html = read(page + 'index.html');
    assert.match(html, /<html lang="de"/);
    assert.ok(html.includes('rel="canonical" href="' + root.href + page + '"'));
    assert.equal(html.match(/<h1(?: |>|\n)/g)?.length, 1);
    assert.ok(!html.includes('localhost'));
    assert.ok(!html.includes('/Users/'));
    if (page) assert.ok(html.includes('mailto:support-verschlafen@hildebrandt.io'));
    for (const [, ref] of html.matchAll(/(?:href|src)="(.*?)"/g)) {
      const url = new URL(ref, new URL(page, root));
      if (url.origin !== root.origin) {
        assert.match(ref, /^(https:|mailto:)/);
        continue;
      }
      assert.ok(url.pathname.startsWith(root.pathname), 'Incorrect base: ' + ref);
      const file = url.pathname.slice(root.pathname.length) + (url.pathname.endsWith('/') ? 'index.html' : '');
      assert.ok(existsSync('dist/' + file), 'Missing: ' + ref);
      if (url.hash) assert.ok(read(file).includes('id="' + url.hash.slice(1) + '"'), 'Missing anchor: ' + ref);
    }
    for (const [, src] of html.matchAll(/(?:audio|script|img) [^>]*?src="(.*?)"/g)) {
      assert.ok(src.startsWith(root.pathname), 'Unexpected external media: ' + src);
    }
  });
}
test('App Store links open the relevant sections', () => {
  assert.match(read('support/index.html'), /id="bedienungshilfen"/);
  assert.match(read('datenschutz/index.html'), /id="freigaben"/);
});
test('Only three on-demand song previews are embedded', () => {
  const sources = [...read('index.html').matchAll(/<audio[^>]*preload="none"[^>]*src="([^"]+)"/g)];
  assert.equal(sources.length, 3);
  assert.equal(new Set(sources.map(m => m[1])).size, 3);
  for (const [, src] of sources) {
    assert.match(src, /\.wav$/);
    const audio = readFileSync('dist/' + src.slice(root.pathname.length));
    assert.equal(audio.toString('ascii', 0, 4), 'RIFF');
    assert.ok(audio.length > 1_000_000 && audio.length < 3_000_000);
  }
});
test('A five-minute snooze never passes the 07:20 cutoff', () => {
  assert.match(example(0).message, /07:05/);
  assert.match(example(10).message, /07:15/);
  assert.match(example(18).message, /2 Minuten.*07:20/);
  assert.match(example(19).message, /eine Minute.*07:20/);
  assert.match(example(20).message, /Schluss mit Snooze/);
});

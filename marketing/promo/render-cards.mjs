/**
 * Renders the «دفتر كروت» Facebook campaign (December 2026) to out/cards/:
 * five ads at 4:5 (feed) and 9:16 (stories), and the purchase film in both.
 */
import {execFileSync} from 'node:child_process';
import {mkdirSync} from 'node:fs';

const ADS = ['Speed', 'Games', 'Gift', 'Esim', 'Refund'];
const FORMATS = [['Feed', 'feed-4x5'], ['Story', 'story-9x16']];
mkdirSync('out/cards', {recursive: true});

const only = process.argv[2]; // e.g. "stills" or "reels"
if (only !== 'reels') {
  for (const ad of ADS) {
    for (const [f, slug] of FORMATS) {
      const out = `out/cards/${ad.toLowerCase()}-${slug}.png`;
      execFileSync('npx', ['remotion', 'still', `Cards${ad}${f}`, out, '--log=error'], {stdio: 'inherit'});
      console.log(`✓  ${out}`);
    }
  }
}
if (only !== 'stills') {
  for (const [id, name] of [['CardsPenCall', 'pen-call'], ['CardsPenCold', 'pen-cold'], ['CardsPenGift', 'pen-gift'], ['CardsFilm', 'purchase']]) {
    for (const [f, slug] of FORMATS) {
      const out = `out/cards/film-${name}-${slug}.mp4`;
      execFileSync('npx', ['remotion', 'render', `${id}${f}`, out, '--codec=h264', '--crf=16', '--log=error'], {stdio: 'inherit'});
      console.log(`✓  ${out}`);
    }
  }
}

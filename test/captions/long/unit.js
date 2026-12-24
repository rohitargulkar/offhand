// unit.js LIB_DIR: tests how text becomes plain sentences (printer.js) and captions (captions.js)
ObjC.import('Foundation');
var lines = [], bad = 0, good = 0;
function check(what, got, want) {
  if (String(got) === String(want)) { good++; return; }
  bad++; lines.push('FAIL  ' + what + '\n        got  ' + JSON.stringify(got) + '\n        want ' + JSON.stringify(want));
}
function load(p) { return $.NSString.stringWithContentsOfFileEncodingError($(p), $.NSUTF8StringEncoding, null).js; }
function run(argv) {
  var dir = argv[0], cap = new Function(load(dir + '/captions.js') + '\nreturn { split: split, readingTime: readingTime, goesOn: goesOn };')();
  var pr = new Function(load(dir + '/printer.js') + '\nreturn { plain: plain, short: short, finishedPart: finishedPart };')();
  function vis(s) { return s.replace(/\u00A0/g, '~').replace(/\n/g, ' / '); }
  function plain(what, md, want) { check('plain: ' + what, vis(pr.plain(md)), want); }

  // While the AI is still writing: which part can be shown already?
  function finished(what, s, want) { check('still writing: ' + what, pr.finishedPart(s), want); }
  finished('no sentence is complete', 'I opened Safari and', '');
  finished('it may go on after the dot', 'I opened Safari.', '');
  finished('one is complete', 'I opened Safari. Then', 'I opened Safari.');
  finished('two are', 'I opened Safari. It is slow! Now', 'I opened Safari. It is slow!');
  finished('a paragraph is', 'I opened Safari.\n\nThe', 'I opened Safari.');
  finished('titles, short forms and numbers end no sentence', 'I wrote to Dr. Smith at 9 a.m. on Dec. 28 about 3.5 kg', '');
  finished('the number of a list item is no sentence', '1. Open', '');
  finished('bold that is still open waits', 'Fine. **Read this. Then', 'Fine.');
  finished('so does an open link', 'Fine. See [the list. Now', 'Fine.');
  finished('and open code', 'Fine. Use `a. B', 'Fine.');
  finished('a quotation is complete with its mark', 'It says \u201CWelcome.\u201D Now', 'It says \u201CWelcome.\u201D');
  check('goes on: what comes after the captions that have been up', cap.goesOn('One two. Three four.', 'One two. Three\u00A0four. Five six.', ['One two.']), 'Three\u00A0four. Five six.');
  check('goes on: nothing new', cap.goesOn('One two.', 'One two.', ['One two.']), '');
  check('goes on: other words are a new text', cap.goesOn('One two.', 'One three.', ['One two.']), null);
  check('goes on: so is anything when nothing is up', cap.goesOn('', 'One.', []), null);
  var text = 'A parachute works by catching air. When it opens, it slows you down a lot. That is why you land softly. Modern ones look like wings, so you can steer them.';
  for (var n = 1; n < text.length; n++) { // wherever the text is cut, no word is lost or shown twice
    var start = pr.finishedPart(text.slice(0, n));
    if (start) { var up = cap.split(start, 60).slice(0, 1); check('goes on: at ' + n, up.concat(cap.split(cap.goesOn(start, text, up), 60)).join(' '), text); }
  }

  plain('a short note stays as it is', 'Opening Safari', 'Opening Safari');
  plain('bold', 'Typing **Hello from Freefall** into the new document.', 'Typing Hello from Freefall into the new document.');
  plain('heading and text', '## Done\n\nI opened Safari.', 'Done:~I opened Safari.');
  plain('heading alone', '# Done', 'Done');
  plain('heading that ends in #', '# Learn C#', 'Learn C#');
  plain('heading with closing marks', '## Done ##\nI opened Safari.', 'Done:~I opened Safari.');
  plain('a number is no list', '3.', '3.');
  plain('bold line as a heading', '**Checkpoint 1**\nYou have just started.', 'Checkpoint 1:~You have just started.');
  plain('bold opening of a paragraph', '**Checkpoint 1.** You have just started.', 'Checkpoint 1.~You have just started.');
  plain('the same without bold', 'Checkpoint 1. You have just started.', 'Checkpoint 1.~You have just started.');
  plain('bold label', '**Result:** The file is saved.', 'Result:~The file is saved.');
  plain('bold label, colon outside', '**Note**: it works', 'Note:~it works');
  plain('bullets', '- Opened Safari\n* Searched for cats\n\u2022 Played the first video', 'Opened Safari. / Searched for cats. / Played the first video');
  plain('numbers', '1. Open Settings\n2. Click **Wi-Fi**.\n3) Close it', 'Open Settings. / Click Wi-Fi. / Close it');
  plain('intro and list', 'I did this:\n\n- Opened Safari\n- Searched', 'I did this:~Opened Safari. / Searched');
  plain('list inside a list', '- Fruit\n  - Apples\n  - Pears', 'Fruit. / Apples. / Pears');
  plain('ticked boxes', '- [x] Buy milk\n- [ ] Call home', 'Buy milk. / Call home');
  plain('link', 'See [the playlist](https://youtube.com/watch?v=abc_def) now.', 'See the playlist now.');
  plain('link with brackets in the address', 'See [Mercury](https://en.wikipedia.org/wiki/Mercury_(planet)) now.', 'See Mercury now.');
  plain('short address', 'I opened https://www.youtube.com/.', 'I opened youtube.com.');
  plain('long address', 'It is at https://docs.google.com/document/d/1A2b3C4d5E6f7G8h9I0jKlMnOp/edit?usp=sharing.', 'It is at docs.google.com.');
  plain('address in angle brackets', 'Go to <https://example.com>', 'Go to example.com');
  plain('address with underscores', 'At https://example.com/a_b_c/d_e now', 'At example.com/a_b_c/d_e now');
  plain('bold address', '**https://example.com**.', 'example.com.');
  plain('code keeps its stars', 'Use `*.txt` and `*.md`, or `__init__.py`.', 'Use *.txt and *.md, or __init__.py.');
  plain('bold around code', '**Run `ls -la` now**', 'Run ls -la now');
  plain('names and sums', 'snake_case_name and 2 * 3 * 4 and 5*3*2 stay', 'snake_case_name and 2 * 3 * 4 and 5*3*2 stay');
  plain('italic and the rest', '*really* _good_, ~~bad~~ ***both***', 'really good, bad both');
  plain('escaped stars', '\\*not italic\\*', '*not italic*');
  plain('quote', '> Quoted line\n> goes on', 'Quoted line goes on');
  plain('table', '| App | Price |\n|---|:---:|\n| Safari | free |', 'App, Price. / Safari, free');
  plain('code block', 'Type this:\n```sh\nls -la\n```\nIt lists all files.', 'Type this:~\u201Cls -la\u201D. / It lists all files.');
  plain('line breaks between statements', 'The name is Ann\nThe price is $5', 'The name is Ann. / The price is $5');
  plain('labels keep their values', 'Name: Ann\nPrice: $5', 'Name:~Ann. / Price:~$5');
  plain('double underscores', 'It is __saved__ as my__var__name', 'It is saved as my__var__name');
  plain('tabs and odd spaces', 'One\ttwo\u2009three  four', 'One two three four');
  plain('bold labels in a list', '- **Safari**: opened\n- **Notes**: closed', 'Safari:~opened. / Notes:~closed');
  plain('a price and a time are no labels', 'It costs 3.50 and starts at 10:30 today.', 'It costs 3.50 and starts at 10:30 today.');
  plain('a wrapped sentence', 'I opened the document that you asked for and changed the title in\nTextEdit, then saved it.', 'I opened the document that you asked for and changed the title in TextEdit, then saved it.');
  plain('a line across', 'One.\n\n---\n\nTwo.', 'One. / Two.');
  plain('only marks', '***\n\n##', '##');
  plain('emoji at the end of a line', 'All set \u{1F389}\n\nNext part', 'All set \u{1F389} / Next part');
  plain('Windows line ends', 'One\r\n\r\nTwo', 'One. / Two');
  plain('hard spaces of its own', '10\u00A0km away', '10 km away');
  plain('nothing', '', ''); plain('null', null, '');
  plain('a very long line keeps every word', 'The **page** is `open` now. '.repeat(250), 'The page is open now. '.repeat(250).trim());
  plain('a very long word stays whole', '[a'.repeat(3000), '[a'.repeat(3000));
  plain('a very long line of nothing', '[](x) '.repeat(1000), '');
  ['`', '[', '![', '@', 'a.', '<a.', '*a ', '_a ', '\\*', '(b)', 'a', '\u{1F600}'].forEach(function (unit) { // an odd, long text must never hold up the printer
    var t = Date.now(); pr.plain('x <' + unit.repeat(24000 / unit.length)); t = Date.now() - t;
    check('plain: 24,000 characters of ' + unit + ' take less than a second', t < 1000 ? 'yes' : t + ' ms', 'yes');
  });

  function cuts(what, text, want) { check('split: ' + what, cap.split(text, 167).join(' | '), want); }
  cuts('a short text stays whole', 'Opening Safari', 'Opening Safari');
  cuts('short sentences share', 'I opened Safari. I searched for cats. The first video is playing.', 'I opened Safari. I searched for cats. The first video is playing.');
  var S1 = 'The first sentence is long enough to need a caption of its own because it has a lot to say about the page.', S2 = 'The second one is about as long and also keeps going for quite a while before it ends at this very point.';
  cuts('sentence ends first', S1 + ' ' + S2, S1 + ' | ' + S2);
  cuts('then commas', 'I opened the settings window and looked for the network page, which was hidden behind another menu this time, and then I turned on the switch for the wireless network that you had named in your task.',
    'I opened the settings window and looked for the network page, which was hidden behind another menu this time, | and then I turned on the switch for the wireless network that you had named in your task.');
  cuts('then a dash without spaces', 'I opened the settings window and looked for the network page behind the other menu\u2014it took a while because the names of the pages have changed in the newest version of the system on this Mac.',
    'I opened the settings window and looked for the network page behind the other menu\u2014 | it took a while because the names of the pages have changed in the newest version of the system on this Mac.');
  // One sentence that is just too long, whose only comma comes before the last word: not "... a year ago, | unfortunately."
  var lonely = 'The document with the numbers that you asked me to find in the folder for the trip was saved on the desktop next to the older pictures from a year ago, unfortunately.';
  lonely = lonely.replace('the older pictures', 'the older pictures and films');
  check('split: the test sentence is a fair one', lonely.length > 167 && lonely.indexOf(',') < 167, true);
  var tail = cap.split(lonely, 167);
  check('split: no last word on its own', tail.length + ' captions, the shortest has more than 5 words: ' + tail.every(function (p) { return p.split(' ').length > 5; }), '2 captions, the shortest has more than 5 words: true');
  lines.push('for reading, a sentence without a good comma:\n    ' + tail.join('\n    '));
  var apart = cap.split(('Checkpoint 7.\u00A0' + S1.slice(0, -1) + ' and because it goes on for longer than anyone would like. ').repeat(2), 167);
  check('split: a heading never ends a caption', apart.some(function (p) { return /Checkpoint 7\.$/.test(p); }), false);
  check('split: a title is no sentence end', cap.split('I wrote to Dr. Smith about the meeting on Friday and asked whether the room on the second floor would be free. ' + 'He answered that Mrs. Jones has the key, e.g. for early visitors.', 167).join(' | '),
    'I wrote to Dr. Smith about the meeting on Friday and asked whether the room on the second floor would be free. | He answered that Mrs. Jones has the key, e.g. for early visitors.');
  cuts('a date is no sentence end', 'The cheapest flight I found is $189.00 on Dec. 28 at 6:45 a.m. with United, nonstop, San Francisco to Seattle, and the next one is $214 at 9:10 a.m. with Alaska Airlines on the same day.',
    'The cheapest flight I found is $189.00 on Dec. 28 at 6:45 a.m. with United, nonstop, San Francisco to Seattle, | and the next one is $214 at 9:10 a.m. with Alaska Airlines on the same day.');
  cuts('two emoji after a sentence', S1 + ' \u{1F389} \u{1F389} ' + S2, S1 + ' \u{1F389} \u{1F389} | ' + S2);
  cuts('German quotation marks', '\u201E' + S1 + '\u201C \u201E' + S2 + '\u201C', '\u201E' + S1 + '\u201C | \u201E' + S2 + '\u201C');
  check('readingTime: short', cap.readingTime('Hi'), 2500);
  check('readingTime: 170 characters', cap.readingTime('x'.repeat(170)), 11000);
  check('short() never halves an emoji', pr.short('x'.repeat(8) + '\u{1F389}\u{1F389}', 10), 'x'.repeat(8) + '\u2026');

  // Random texts against the rules. The emoji boundaries come from the browser engine, not from macOS as in captions.js.
  var seed = 7; function rnd(n) { seed = (seed * 1103515245 + 12345) % 2147483648; return Math.floor(seed / 65536) % n; }
  var vocab = 'the a of to and I you it page file window button search opened clicked found which because then after settings Safari YouTube Mac music "lofi" (beta) document configuration screen 3.5 1,500 U.S. Dr. e.g. well-known don\u2019t caf\u00E9'.split(' ');
  var emoji = ['\u{1F389}', '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}', '\u{1F1EB}\u{1F1F7}', '\u{1F44D}\u{1F3FD}', '\u2764\uFE0F'];
  var seg = new Intl.Segmenter('en', { granularity: 'grapheme' });
  function sentence(max, commas) {
    var n = 3 + rnd(max), w = [];
    for (var i = 0; i < n; i++) w.push(vocab[rnd(vocab.length)] + (commas && i < n - 1 && rnd(7) === 0 ? ',' : ''));
    if (rnd(12) === 0) w.push(emoji[rnd(emoji.length)]);
    if (rnd(60) === 0) { var long = ''; while (long.length < 200) long += rnd(2) ? emoji[rnd(emoji.length)] : '/folder' + rnd(99); w.push(long); }
    w[0] = 'We'; w.push('end' + '.!?'[rnd(3)]);
    return w.join(' ');
  }
  var stats = { texts: 0, captions: 0, tiny: 0, midSentence: 0, lost: 0, long: 0, inWord: 0, inEmoji: 0, tied: 0 }, sample = [];
  for (var k = 0; k < 1500; k++) {
    var paras = [], allFit = true;
    for (var p = 1 + rnd(3); p > 0; p--) {
      var ss = []; for (var q = 1 + rnd(5); q > 0; q--) ss.push(sentence(k % 2 ? 18 : 60, k % 3));
      if (rnd(3) === 0) ss[0] = 'Step ' + rnd(9) + '.\u00A0' + ss[0];
      ss.forEach(function (x) { if (x.length > 167) allFit = false; });
      paras.push(ss.join(' '));
    }
    var text = paras.join('\n'), parts = cap.split(text, 167);
    stats.texts++; stats.captions += parts.length;
    if (parts.join('').replace(/ /g, '') !== text.replace(/[ \n]/g, '')) { stats.lost++; continue; }
    var pos = 0, marks = {}; if (/\/folder/.test(text)) Array.from(seg.segment(text)).forEach(function (g) { marks[g.index] = 1; });
    parts.forEach(function (c, i) {
      if (c.length > 167) stats.long++;
      if (parts.length > 1 && c.split(' ').length <= 2 && c.length <= 30) { stats.tiny++; if (sample.length < 6) sample.push(parts.slice(Math.max(0, i - 1), i + 2).join(' | ')); }
      while (/[ \n]/.test(text[pos])) pos++;
      pos += c.length;                                                     // where this caption ends in the text (a space for each line break)
      if (text.slice(pos - c.length, pos).replace(/\n/g, " ") !== c) stats.lost++;
      if (i === parts.length - 1) return;
      var between = text[pos];
      if (between === '\u00A0') stats.tied++;
      if (between !== ' ' && between !== '\n') {
        var a = pos, b = pos; while (a > 0 && !/[ \n]/.test(text[a - 1])) a--; while (b < text.length && !/[ \n]/.test(text[b])) b++;
        if (b - a <= 167) stats.inWord++;
        if (!marks[pos]) stats.inEmoji++;
      }
      if (allFit && !/ end[.!?]$/.test(c)) stats.midSentence++; // every sentence here stops with "end", so a cut after "Dr." counts too
    });
  }
  check('random: nothing lost or repeated', stats.lost, 0); check('random: no caption too long', stats.long, 0);
  check('random: no word cut that fits a caption', stats.inWord, 0); check('random: no emoji cut', stats.inEmoji, 0);
  check('random: headings keep their text', stats.tied, 0);
  check('random: no cut in mid-sentence when every sentence fits', stats.midSentence, 0);
  lines.push('random: ' + stats.texts + ' texts, ' + stats.captions + ' captions, ' + stats.tiny + ' of them one or two words' + (sample.length ? ', for example:\n    ' + sample.join('\n    ') : ''));
  lines.push(good + ' ok, ' + bad + ' failed');
  return lines.join('\n');
}

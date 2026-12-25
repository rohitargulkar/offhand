// parts.js CAPTIONS_JS FILE: the captions of a plain text and how long each stays up, one per line: SECONDS<tab>TEXT
ObjC.import('Foundation');
function load(p) { return $.NSString.stringWithContentsOfFileEncodingError($(p), $.NSUTF8StringEncoding, null).js; }
function run(argv) {
  var cap = new Function(load(argv[0]) + '\nreturn { numbered: numbered, readingTime: readingTime };')();
  return cap.numbered(load(argv[1]).trim(), 167).map(function (c) { return (cap.readingTime(c) / 1000).toFixed(2) + '\t' + c.replace(/\u00A0/g, ' '); }).join('\n');
}

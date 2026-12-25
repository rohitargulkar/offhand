# see-through.pl CAPTIONS_JS: changes a COPY of captions.js for tests. Its window is see-through, and it logs to stderr
# when it shows or hides something, how many lines each caption needs, and (with SHOTS=DIR) saves a picture of each.
use strict; use warnings; local $/;
open my $f, '<', $ARGV[0] or die; my $t = <$f>; close $f;
my @pairs = (
  [ 'panel.opaque = false;', 'panel.opaque = false; panel.alphaValue = 0;' ],
  [ 'function show(text) {', 'function show(text) { console.log(Date.now() / 1000 + "\tscreen\tshow " + text.replace(/[\u00A0\n]/g, " "));' ],
  [ 'if (visible) { panel.orderOut($());', 'if (visible) { console.log(Date.now() / 1000 + "\tscreen\thide"); panel.orderOut($());' ],
  [ 'panel.display;', 'panel.display; testNotes(label, box, lineH);' ],
);
for (@pairs) { my ($a, $b) = @$_; my $n = () = $t =~ /\Q$a\E/g; die "see-through.pl: found $n times: $a\n" if $n != 1; my $i = index($t, $a); substr($t, $i, length $a) = $b; }
$t .= <<'JS';

var testShots = 0;
function testNotes(label, box, lineH) {
  label.maximumNumberOfLines = 0;
  var h = Number(label.cell.cellSizeForBounds({ origin: { x: 0, y: 0 }, size: { width: 720, height: 10000 } }).height);
  label.maximumNumberOfLines = 3;
  console.log(Date.now() / 1000 + '\tlines\t' + Math.round(h / lineH));
  var dir = ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('SHOTS'));
  if (!dir) return;
  var rep = box.bitmapImageRepForCachingDisplayInRect(box.bounds);
  box.cacheDisplayInRectToBitmapImageRep(box.bounds, rep);
  rep.representationUsingTypeProperties(4, $()).writeToFileAtomically($(dir + '/' + ('0' + ++testShots).slice(-2) + '.png'), true);
}
JS
open $f, '>', $ARGV[0] or die; print $f $t; close $f;

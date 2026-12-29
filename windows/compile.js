// Builds windows/helper.cs once for each version of it, with the compiler that comes with Windows. Returns the path of the program.
'use strict';
const fs = require('fs'), path = require('path'), os = require('os'), crypto = require('crypto'), { spawnSync } = require('child_process');
const NET = path.join(process.env.WINDIR || 'C:\\Windows', 'Microsoft.NET', 'Framework64', 'v4.0.30319'), META = path.join(process.env.WINDIR || 'C:\\Windows', 'System32', 'WinMetadata');

// what: 'helper', 'key' (windows/key.cs), 'mic' (windows/mic.cs) or 'button' (windows/button.cs)
function build(what, state) {
  const source = path.join(__dirname, what + '.cs'), text = fs.readFileSync(source), dir = path.join(state || path.join(os.homedir(), '.offhand'), 'programs');
  const exe = path.join(dir, 'offhand-' + what + '-' + crypto.createHash('sha256').update(text).digest('hex').slice(0, 12) + '.exe');
  if (fs.existsSync(exe)) return exe;
  if (!fs.existsSync(path.join(NET, 'csc.exe'))) throw new Error('The compiler of the .NET Framework isn\'t there: ' + NET);
  fs.mkdirSync(dir, { recursive: true });
  const refs = ['System.dll', 'System.Core.dll', 'System.Drawing.dll', 'System.Windows.Forms.dll', 'System.Web.Extensions.dll', 'Microsoft.CSharp.dll', 'System.Runtime.dll', 'System.Threading.Tasks.dll', 'System.Runtime.InteropServices.WindowsRuntime.dll', 'System.Runtime.WindowsRuntime.dll'].map(f => path.join(NET, f))
    .concat(['WindowsBase.dll', 'UIAutomationClient.dll', 'UIAutomationTypes.dll'].concat(what === 'button' ? ['PresentationCore.dll', 'PresentationFramework.dll'] : []).map(f => path.join(NET, 'WPF', f)))
    .concat(what === 'button' ? [path.join(NET, 'System.Xaml.dll')] : ['Windows.Foundation.winmd', 'Windows.Media.winmd', 'Windows.Graphics.winmd', 'Windows.Globalization.winmd', 'Windows.Storage.winmd'].map(f => path.join(META, f)));
  const half = exe + '.' + process.pid + '.exe';
  const r = spawnSync(path.join(NET, 'csc.exe'), ['/nologo', '/target:winexe', '/platform:x64', '/optimize+', '/warn:1', '/out:' + half].concat(refs.map(f => '/r:' + f), source), { encoding: 'utf8', windowsHide: true });
  if (r.status !== 0) throw new Error('The ' + what + ' program could not be built:\n' + (r.stdout || '') + (r.stderr || ''));
  try { fs.renameSync(half, exe); } catch (e) { if (!fs.existsSync(exe)) throw e; fs.unlinkSync(half); }   // another window was quicker
  return exe;
}
const helper = state => build('helper', state), key = state => build('key', state), mic = state => build('mic', state), button = state => build('button', state);
module.exports = { helper, key, mic, button };
if (require.main === module) { const t = Date.now(); if (process.argv[2] === '--key') console.log(key(process.argv[3])); else if (process.argv[2] === '--mic') console.log(mic(process.argv[3])); else if (process.argv[2] === '--button') console.log(button(process.argv[3])); else console.log(helper(process.argv[2]) + '\n' + button(process.argv[2]) + '  (' + (Date.now() - t) + ' ms)'); }

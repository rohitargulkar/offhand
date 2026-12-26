#!/usr/bin/env python3
"""The file tools (find_files, open_file, move_files) of the real server on a throwaway home folder. Opens and touches nothing else."""
import json,os,subprocess,shutil,sys,tempfile,time
REPO=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); S=os.path.realpath(tempfile.mkdtemp(prefix='offhand-files-')); H=S+'/home'
for d in ('Desktop','Documents/Taxes','Documents/Old/Deep','Downloads/Lib.photoslibrary/in','Library','Documents/Me.app/Contents'): os.makedirs(f'{H}/{d}')
def put(p,t='x'): open(f'{H}/{p}','w').write(t)
for p in ('Documents/a.pdf','Documents/b.pdf','Documents/Taxes/b.pdf','Documents/run.command','Documents/.secret','Library/keys.txt','Documents/Old/Deep/Café 2025.pdf','Downloads/Lib.photoslibrary/in/x.jpg','Documents/Me.app/Contents/a.txt','Documents/-rf x.pdf','Documents/$(touch pwned).txt'): put(p,p)
os.symlink(H+'/Library',H+'/Documents/link'); os.symlink(H+'/Library/keys.txt',H+'/Documents/keys.txt')
run=S+'/run'; os.makedirs(run); rules=run+'/rules-apps'; open(rules,'w').write('')
subprocess.run(['osascript','-l','JavaScript',REPO+'/test/make-fake-screen.js',run+'/screen.png'],capture_output=True)
env=dict(os.environ,HOME=H,OFFHAND_STOP_FILE=run+'/STOP',OFFHAND_LOG=run+'/log',OFFHAND_FAKE_SCREEN=run+'/screen.png',OFFHAND_APP_RULES=rules,OFFHAND_SHARE='0',OFFHAND_LOOK_FIRST='1')
p=subprocess.Popen(['osascript','-l','JavaScript',REPO+'/lib/mac-mcp.js','--serve','filetest'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,env=env,text=True); n=0
def call(tool,**a):
    global n; n+=1; p.stdin.write(json.dumps(dict(jsonrpc='2.0',id=n,method='tools/call',params=dict(name=tool,arguments=a)))+'\n'); p.stdin.flush()
    import time; r=json.loads(p.stdout.readline())['result']; time.sleep(.35); return ' '.join(c.get('text','') for c in r['content'])
def tree(): return sorted(os.path.relpath(os.path.join(r,f),H)+'='+(os.readlink(os.path.join(r,f)) if os.path.islink(os.path.join(r,f)) else open(os.path.join(r,f)).read()) for r,d,fs in os.walk(H) for f in fs+[x for x in d if os.path.islink(os.path.join(r,x))])
bad=0; ok=0
def check(name,c,info=''):
    global bad,ok
    if c: ok+=1
    else: bad+=1; print('FAIL',name,info[:300])
r=call('find_files',words='cafe'); r2=call('find_files',words='café'); check('accents',  'Café' in r2,r2)
r=call('find_files',folder='Documents'); check('list','a.pdf' in r and '.secret' not in r and 'Contents' not in r and 'keys.txt' not in r and '-rf x.pdf' in r,r)
r=call('find_files',words='x'); check('no library insides','x.jpg' not in r,r)
for f in ('Library','/etc','Documents/../Library','~/.ssh','Documents/link','Documents/link/keys.txt','Documents/Me.app/Contents'): r=call('find_files',folder=f); check('look in '+f,'keys' not in r.replace(f,'') and ('Nothing was done' in r or "isn't a folder" in r),r)
before=tree()
M=lambda a,b,**k: call('move_files',moves=[{'from':a,'to':b}],**k)
for a,b in [('Documents/b.pdf','Documents/Taxes/'),('Documents/b.pdf','Documents/A.PDF'),('Documents/a.pdf','Library/'),('Documents/a.pdf','Documents/../Library/a.pdf'),('Library/keys.txt','Documents/'),('Documents/.secret','Desktop/'),('Documents/a.pdf','Documents/.hidden.pdf'),('Documents/a.pdf','Documents/link/'),('Documents/link/keys.txt','Desktop/'),('Documents/keys.txt','Desktop/'),('Documents/a.pdf','Documents/a.command'),('Documents/a.pdf','Documents/a'),('Documents','Desktop/'),('Documents/Old','Documents/Old/Deep/'),('Documents/a.pdf','Documents/None/'),('Documents/a.pdf','Documents/Me.app/'),('Documents/Me.app/Contents/a.txt','Desktop/'),('Downloads/Lib.photoslibrary/in','Desktop/'),('/etc/hosts','Desktop/'),('Documents/nope.pdf','Desktop/'),('Documents/a.pdf',''),('','Desktop/')]:
    r=M(a,b); check(f'refuse {a} -> {b}', 'Nothing was done' in r and tree()==before, r)
r=call('move_files',moves=[{'from':'Documents/a.pdf','to':'Desktop/'},{'from':'Documents/nope.pdf','to':'Desktop/'}]); check('all or nothing',tree()==before,r)
r=call('move_files',moves=[{'from':'Documents/a.pdf','to':'Desktop/z.pdf'},{'from':'Documents/b.pdf','to':'Desktop/Z.pdf'}]); check('two to one name',tree()==before,r)
r=call('move_files',moves=[{'from':'Documents/a.pdf','to':'Desktop/'}]*31); check('31',tree()==before,r)
r=call('move_files',moves='x'); check('odd input',tree()==before,r)
r=call('move_files',new_folder='Documents/Evil.app'); check('no app folder',not os.path.exists(H+'/Documents/Evil.app'),r)
for f in ('Documents/run.command','Documents/Me.app','Library/keys.txt','Documents/keys.txt','https://x.com','Documents/$(touch pwned).command'): r=call('open_file',path=f); check('open '+f,'Nothing was' in r,r)
open(rules,'w').write('no app Finder\n'); r=M('Documents/a.pdf','Desktop/'); check('Finder locked',tree()==before and 'locked' in r,r); open(rules,'w').write('')
r=call('move_files',new_folder='Documents/New',moves=[{'from':'Documents/a.pdf','to':'Documents/New/'},{'from':'Documents/-rf x.pdf','to':'Documents/New/minus.pdf'},{'from':'Documents/$(touch pwned).txt','to':'Documents/New/'}])
check('good move',r.startswith('Done') and os.path.exists(H+'/Documents/New/a.pdf') and os.path.exists(H+'/Documents/New/minus.pdf') and not os.path.exists(H+'/Documents/a.pdf') and open(H+'/Documents/New/a.pdf').read()=='Documents/a.pdf',r)
r=M('Documents/New/a.pdf','Documents/New/renamed.pdf'); check('rename',os.path.exists(H+'/Documents/New/renamed.pdf'),r)
r=M('Documents/Old/Deep/Café 2025.pdf','Desktop/'); check('accent move',any('2025' in x for x in os.listdir(H+'/Desktop')),r)
check('nothing lost',len(tree())==len(before) and sorted(x.split('=')[1] for x in tree())==sorted(x.split('=')[1] for x in before)); check('no command ran',not subprocess.run(['find',S,'-maxdepth','4','-name','pwned*'],capture_output=True,text=True).stdout)
now=tree(); open(run+'/STOP','w').write('x'); r=M('Documents/b.pdf','Desktop/'); check('stop',tree()==now and 'STOP' in r,r)
p.stdin.close(); p.wait(5); os.remove(run+'/STOP')
env['OFFHAND_DRY_RUN']='1'; p=subprocess.Popen(['osascript','-l','JavaScript',REPO+'/lib/mac-mcp.js','--serve','filetest'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,env=env,text=True)
r=call('move_files',new_folder='Documents/Dry',moves=[{'from':'Documents/b.pdf','to':'Documents/Dry/'}]); check('dry run moves nothing',tree()==now and not os.path.exists(H+'/Documents/Dry') and r.startswith('Done'),r)
r=call('open_file',path='Documents/b.pdf'); check('a document may be opened (dry run)',r.startswith('Done'),r)
p.stdin.close(); p.wait(5); shutil.rmtree(S); sys.exit(print(ok,'passed',bad,'failed') or bad>0)

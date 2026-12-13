"""Local-only tests. No provider processes, conversation data or user documents."""
import json,sys,zipfile,tempfile,time,subprocess
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path('work/src').resolve()))
import engine as e, limits
doc=e.documents
with tempfile.TemporaryDirectory() as tmp:
    root=Path(tmp)
    def file(name,data):
        p=root/name
        p.write_bytes(data)
        return dict(path=str(p),name=name,kind='file')
    base=file('sample test 中文.txt','pine-87 · D⚡'.encode())
    shots=[dict(file('picture '+str(i)+'.png',b'\x89PNG\0'),kind='image') for i in [1,2]]
    folder=dict(kind='folder',path=str(root))
    refs=[*shots,base,folder]
    images,message=doc.prepare(refs)
    assert len(images)==2 and all(str(i+1)+'.png' in img for i,img in enumerate(images))
    assert 'pine-87 · D⚡' in message and 'picture' in message and message.count('D⚡')==1
    assert 'pine-87' not in doc.prepare([folder])[1]
    for ext,member in [('docx','word/document.xml'),('pptx','ppt/slides/slide1.xml'),('xlsx','xl/sharedStrings.xml')]:
        f=root/('test.'+ext)
        with zipfile.ZipFile(f,'w') as z:
            z.writestr(member,'<p>Test <b>office-623</b></p>')
            z.writestr('irrelevant.xml','<p>unselected-4</p>')
        report=doc.prepare([dict(kind='file',path=str(f))])[1]
        assert 'office-623' in report and 'unselected-4' not in report
    assert 'excerpt' not in doc.prepare([file('bad.docx',b'xx\0')])[1]
    assert 'excerpt' not in doc.prepare([file('binary',b'abc\x00abc')])[1]
    assert 'pdf-test' in doc.prepare([dict(file('note.pdf',b'pdf\0'),excerpt='pdf-test')])[1]
    _,large=doc.prepare([file('big.txt',b'Z'*19000)]*5)
    assert large.count('Z')==48000 and large.count('excerpt_truncated')==3
    try:doc.prepare([base]*13)
    except ValueError:pass
    else:raise AssertionError("Attachment cap failed")
    try:doc.prepare([dict(kind='file',path=str(root/'gone'))])
    except FileNotFoundError:pass
    else:raise AssertionError("Missing input should be reported")
    calls=[]
    class MockProcess:
        returncode=0
        def __init__(self,args,**kw):
            self.args=args
            assert kw['start_new_session']
            if args[0]==str(e.BIN[e.D]):
                assert kw['cwd']!=root.resolve() and not list(kw['cwd'].iterdir())
            else:assert kw['cwd']==root.resolve()
        def communicate(self,data,timeout=None):
            args=self.args
            whole=(data or b'').decode()+' '.join(args)
            calls.append(args[0])
            if str(e.BIN[e.C])==args[0]:
                assert args.count('--image')==2 and 'pine-87' in whole
                assert args[-1]=='-'
                for img in images:
                    assert img in args and args[args.index(img)-1]=='--image'
            else:
                assert '--image' not in args and 'pine-87' not in whole and not any(img in whole for img in images)
            if args[0]==str(e.BIN[e.A]):
                assert 'Top secret QA prompt' in json.loads(data)['message']['content']
                assert 'Top secret QA prompt' not in ' '.join(args)
                assert 'plan' in args and 'stream-json' in args and '--sandbox' in args
                end={'event':'result','result':{'response':'PASS\nlocal test','status':'SUCCESS'}}
                return (json.dumps(end)+'\n').encode(),b''
            if args[0]==str(e.BIN[e.D]):
                assert 'Top secret QA prompt' not in whole and 'read-only' in args
            return b'PASS\nlocal test',b''
    with patch.object(e,'emit',lambda *x: None),patch.object(subprocess,'Popen',MockProcess),patch.object(e.os,'access',return_value=True):
        out=e.main(dict(mode='Team',profile='All Out',prompt='Top secret QA prompt',root=str(root),attachments=refs))
        assert out=='Reviews passed' and len(calls)==7
    print('Passed images, Unicode paths, text, PDF text, Office, truncation, broken files, folders, concurrent routing and CLI isolation.')
    sample=root/'tiny-inventory'
    sample.mkdir()
    assert not e.inventory_names(sample)
    for f in ('.env','auth.json','client-secret.txt','key.pem','notes.txt','sample_test.py'):
        (sample/f).write_text('Must not appear anywhere.')
    (sample/'linked.txt').symlink_to(sample/'notes.txt')
    (sample/'node_modules').mkdir()
    (sample/'node_modules/skip.txt').write_text('Ignore me')
    filenames=e.inventory_names(sample)
    assert filenames==['sample_test.py','notes.txt']
    assert e.ordered_inventory(filenames,'[1,1,0,-1,101,true]')=='• notes.txt\n• sample_test.py'
    assert e.ordered_inventory(filenames,'invented file and comments')=='• sample_test.py\n• notes.txt'
    print('Passed name-only inventory, temporary workspace, hidden paths, symlinks, unsafe names and injected output.')
t=int(time.time())
report=dict(rateLimits={'limitId':'codex','primary':{'windowDurationMins':10080,'usedPercent':10,'resetsAt':t+20}},
            rateLimitsByLimitId={'codex':{'primary':{'windowDurationMins':300,'usedPercent':25,'resetsAt':t+40},
                                         'secondary':{'windowDurationMins':10080,'usedPercent':100,'resetsAt':t+5}},
                                 'extra':{'limitName':'Test group','primary':{'windowDurationMins':1440,'usedPercent':10,'resetsAt':t-10}}})
rows=limits.codex_rows(report)
assert [x['percent'] for x in rows]==[75,0,None] and [x['name'] for x in rows]==['5 hours','Weekly','Test group · Daily']
assert not limits.codex_rows({})
assert not limits.codex_rows({'rateLimits':{'limitId':'codex','primary':None}})
assert all(set(x)=={'name','percent','reset','stamp'} for x in rows)
print('Passed multiple buckets, deduplication, zero remaining, expired and missing limit windows.')

# Stall one provider without blocking the other. Closing the generator joins
# only these local test workers. No accounts or external processes are used.
import threading
ready,unblock=threading.Event(),threading.Event()
def slow_failure():
    ready.set()
    if not unblock.wait(4):raise TimeoutError()
    raise ValueError('synthetic failure')
def fast():
    assert ready.wait(2)
    return rows
with patch.object(limits,'codex',slow_failure),patch.object(limits,'agy',fast):
    stream=limits.snapshots()
    try:
        assert next(stream)=={'Antigravity':rows}
    finally:
        unblock.set()
    assert list(stream)==[{'Codex':[]}]
print('Passed independent usage updates with a stalled or unavailable provider.')

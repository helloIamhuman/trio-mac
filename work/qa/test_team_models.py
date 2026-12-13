"""Verify routing without using any model credits, files or account credentials."""
from pathlib import Path
from tempfile import TemporaryDirectory
import sys, json, threading, concurrent.futures
sys.path.insert(0,str(Path('work/src').resolve()))
import engine as e
e.BIN={k:Path(sys.executable) for k in e.BIN}
lib=e.direct.library
snapshot=lib.gemini_models('''Fetching available models...
gemini-4-neon-high    Gemini 4 Neon (High)
gemini-4-neon-high    Gemini 4 Neon (High)
gemini-4-hydrogen-low\tGemini 4 Hydrogen (Low)
gemini-pro-orchestrator\tOrchestrator (Carbon)
gemini-pro-orchestrator-neon   Gemini Orchestrator
claude-other\tOther model
--flag  Gemini test
gemini-test  Secret: signed in
''')
assert [m['id'] for m in snapshot['models']]==['gemini-4-neon-high','gemini-4-hydrogen-low']
for key,bad in [('geminiModel','--no-sandbox'),('geminiModel','gemini-x\n--evil'),('geminiModel','gemini-pro-orchestrator'),('geminiModel',123),('deepseekModel','../../patch.yml'),('deepseekModel','deepseek-flash\n- id: foo'),('deepseekModel',{})]:
    try:lib.team_preferences({'mode':'Team',key:bad})
    except ValueError:pass
    else:raise AssertionError(key)
assert lib.team_preferences(dict(mode='Team'))==('','deepseek-flash')
assert lib.team_preferences(dict(mode=e.A,geminiModel='gemini-4-unknown'))==('','deepseek-flash')
def test(mode,gem,dsh):
    auto=mode=='Auto'
    request=dict(root=str(Path('work/qa/fixtures').resolve()),prompt='private-goal',mode='Team',profile=mode,
                 geminiModel=gem,deepseekModel=dsh,model='sample',effort='high',ceiling='Serious')
    seen=[]
    def run(who,prompt,write,root):
        args=e.cmd(who,write)
        seen.append(who)
        if who==e.D:
            assert not write and 'private-goal' not in prompt and not list(root.iterdir())
            assert args[-5:]==['--permission-mode','read-only','--approval-policy','never','-']
            overlays=[Path(args[i+1]) for i,v in enumerate(args) if v=='--patch']
            assert len(overlays)==(1 if dsh=='deepseek-flash' else 2)
            assert 'model: '+dsh+'\n' in overlays[-1].read_text()
            assert e.documents.current.get()[1]==''
            return '[1]'
        if who==e.A:
            assert not write and '--sandbox' in args and 'plan' in args
            assert (args[args.index('--model')+1] if '--model' in args else '')==gem
            if 'Rate it SIMPLE' in prompt:
                return json.dumps(dict(difficulty='COMPLEX',focus='GENERAL',reason='test',plan='plan'))
        else:
            assert args[args.index('--model')+1]=='sample'
            assert 'deepseek' not in str(args).lower()
        return 'PASS\ntest'
    e.run=run
    e.emit=lambda *args: None
    assert 'passed' in e.main(request)
    assert seen.count(e.D)==int(mode in ('Auto','Serious','All Out'))
    assert seen.count(e.A)==(3 if mode=='All Out' else 2)
for mode in ['Efficiency','Auto','Balanced','Serious','All Out']:
    for gem in ('','gemini-4-neon-high'):
        for dsh in lib.DEEPSEEK:test(mode,gem,dsh)
def probe(index):
    gem,deep='gemini-4-test-'+str(index),lib.DEEPSEEK[index%2]
    e.team_models.set((gem,deep))
    for _ in range(30):
        assert e.cmd(e.A,False)[-1]==gem
        assert ('account-pro.yml' in str(e.cmd(e.D,False)))==(index%2==1)
with concurrent.futures.ThreadPoolExecutor(6) as pool:list(pool.map(probe,range(24)))
print('PASS Gemini discovery, invalid choices, 20 model/workflow combinations, isolated DeepSeek worker and 24 concurrent model settings.')

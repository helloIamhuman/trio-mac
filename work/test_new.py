from pathlib import Path
import sys,threading
sys.path.insert(0,str(Path('work/src').resolve()))
import engine as e
e.BIN={k:Path(sys.executable) for k in e.BIN}
req=dict(mode='Team',root=str(Path('work/qa/fixtures').resolve()),prompt='testing-123')
for policy,expected,cap in [('Efficiency',3,3),('Balanced',5,5),('Serious',6,9),('All Out',7,13)]:
 for outcome in ('PASS','FIX','BLOCKED','offline'):
  log=[]
  def mock(who,prompt,write,root):
   assert not write or who==e.C
   log.append((who,write))
   if who==e.D:
    assert 'testing-123' not in prompt and 'Only list project filenames' in prompt
    assert str(root)!=req['root'] and not list(root.iterdir()) and 'Note.txt' in prompt and 'cedar-490' not in prompt
    if outcome=='offline':raise ValueError('sign-in required')
    return 'inventory-placeholder'
   assert 'inventory-placeholder' not in prompt and 'testing-123' in prompt
   if 'PASS, FIX or BLOCKED' in prompt:return ('PASS' if outcome=='offline' else outcome)+'\nexample'
   return 'work result'
  e.run=mock;e.emit=lambda *a:None
  r=e.main(dict(req,profile=policy))
  assert len(log)==(cap if outcome=='FIX' else expected),(log,r)
  assert ('passed' in r)==(outcome in ('PASS','offline')),r
  assert sum(x[0]==e.D for x in log)==int(policy in ('Serious','All Out'))
  assert log[-1][0]!=e.D
  print(policy,outcome,len(log),r)
print('PASS all profile limits and barriers')

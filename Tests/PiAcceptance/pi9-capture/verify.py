from pathlib import Path
import sys,json,re
root=Path(sys.argv[2])
name='pi9-split-capture'
if sys.argv[1]=='prepare':
 lines=['home','budget rss=1400 stalls50=100','pace 0.45','arg --disable-background-networking','arg --disable-backgrounding-occluded-windows','arg --disable-renderer-backgrounding',
        'seed settings.json {"memberName":"T","hasSeenImportPrompt":true,"toolbarDefaultMigrated":true,"soundEffects":false}',
        'cra://debug?windowSize=1500x900','cra://open?url=${PAGE}?n=left','expect-log loaded 127\\.0\\.0\\.1 \\(HTTP 200\\)','wait 1',
        'cra://action/addRightSplit','cra://navigate?url=${PAGE}?n=right','expect-log GET /page.html\\?n=right','cra://dismiss','wait 1',
        'cra://action/copyURL','wait 0.5','cra://debug?pasteboard=before','expect-log pasteboard before: .*n=right$']
 def evaluate(expr):
  lines.append('cra://debug?cdp=Runtime.evaluate&params='+json.dumps({'expression':expr,'returnByValue':True},separators=(',',':')))
 evaluate("""document.body.innerHTML='<main style="position:relative;height:3600px;background:white"><article id="moving" style="position:absolute;top:1100px;width:200px;height:160px;background:orange">right</article></main>';document.body.style='margin:0';var ticks=0;setInterval(()=>{moving.style.left=(40+(ticks++%35))+'px'},25);'installed'""")
 for scale in [1,2]:
  if scale==2:lines += ['cra://action/zoomIn','cra://action/zoomIn','wait 1']
  evaluate("scrollTo(0,1000);'scroll'")
  lines += ['wait 1']
  for stage in ['before','after']:
   evaluate(f"'capture-{stage}-{scale}/'+location.search+'/'+devicePixelRatio+'/'+scrollY+'/'+ticks")
   if stage=='before':
    lines+=['cra://debug?capturePick=148,160&deeper=1','wait 0.6','cra://debug?key=2,19,1179648&page=1','wait 1',
      f'cra://debug?captureState=started{scale}',f'cra://debug?key=%1B,53,0','wait 1',f'cra://debug?captureState=ended{scale}',
      f'cra://debug?pasteboard=ended{scale}',f'cra://debug?pasteboardImage=ended{scale}']
 lines+=['reject-log fault:']
 (root/'Tests/Scenarios'/(name+'.scenario')).write_text('\n'.join(lines)+'\n')
 sys.exit()
s=(root/'build/scenarios'/name/'stdout.log').read_text(errors='replace')
shots=re.findall(r'capture pick: ARTICLE (\d+),(\d+) (\d+)x(\d+)',s)
assert len(shots)==2,shots
before=re.search('pasteboard before: (.+)',s)[1]
ratios=[]
for i in [1,2]:
 sample=lambda stage:re.search(fr'capture-{stage}-{i}/\?n=right/([.0-9]+)/([.0-9]+)/(\d+)',s)
 a,b=sample('before'),sample('after')
 assert a and b and a[1]==b[1] and abs(float(a[2])-1000)<2 and abs(float(b[2])-1000)<2 and int(b[3])>int(a[3])
 ratios.append(float(a[1]))
 k=ratios[-1]/ratios[0]
 x,y,w,h=map(int,shots[i-1])
 assert 39*k-1<=x<=75*k+1 and abs(y-100*k)<2 and abs(w-200*k)<2 and abs(h-160*k)<2,shots
 assert 'capture state started%d: open=1'%i in s and 'capture state ended%d: open=0'%i in s
 assert re.search(fr'pasteboard ended{i}: (.+)',s)[1]==before and 'pasteboard image ended%d: none'%i in s
assert ratios[1]>ratios[0]
assert not [p for p in (root/'build').rglob('*') if p.is_file() and p.suffix.lower() in ('.png','.jpg','.heic','.jpeg','.webp') and 'Captures' in str(p)]
print('PASS moving right split at both scales',ratios,shots,'scroll 1000, closed twice, URL retained, no board image or capture file')

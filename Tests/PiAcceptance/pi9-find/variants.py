from pathlib import Path
import sys, subprocess, json

scenario = Path(__file__).resolve().parents[1] / 'pi8-find/scenario.py'
original = subprocess.check_output([sys.executable,'-IS',str(scenario),'reverse-key'],text=True)
out=Path(sys.argv[1])
def save(name, value):
    assert 'identifier=2 count=3 ordinal=3 final=true' in value
    assert 'reverse:true' in value
    (out / ('pi9-find-'+name+'.scenario')).write_text(value)
save('embedded',original.replace('home\n','home\nenv CRA_FLAGS=sidebar=window\n',1))
def change(assignments,key):
    # The first key is the displaced shortcut. The next command must be
    # search generation number 2, verifying that the old key did not step.
    base=original.replace('home\n','home\nseed keybindings.json '+json.dumps(assignments,separators=(',',':'))+'\n',1)
    target='cra://debug?key=G,5,1179648&target=find'
    assert base.count(target)==1
    return base.replace(target,target+'\nwait 0.6\n'+key)
save('cleared',change({'findPrevious':[]},'cra://action/findPrevious'))
save('reassigned',change({'findPrevious':[{'key':'j','modifiers':1835008}]},'cra://debug?key=j,38,1835008&target=find'))

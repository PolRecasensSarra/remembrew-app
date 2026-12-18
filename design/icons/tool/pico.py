import sys,re,os
from picosvg.svg import SVG
src,dst=sys.argv[1],sys.argv[2]
for f in sorted(os.listdir(src)):
    s=open(os.path.join(src,f)).read()
    attrs='fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"'
    s=s.replace(' fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"','')
    s=s.replace('currentColor','#000')
    s=re.sub(r'(<svg[^>]*>)',r'\1<g '+attrs+'>',s,1).replace('</svg>','</g></svg>')
    p=SVG.fromstring(s).topicosvg()
    open(os.path.join(dst,f),'w').write(p.tostring())
    print(f,'ok')

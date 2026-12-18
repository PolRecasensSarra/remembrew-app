import sys,os,re,json
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import parse_path
from fontTools.pens.cu2quPen import Cu2QuPen
import pathops
src,out,mapout=sys.argv[1],sys.argv[2],sys.argv[3]
names=sorted(f[:-4] for f in os.listdir(src))
UPM=960; k=UPM/24
order=['.notdef']; glyphs={}; cmap={}; mapping={}
pen=TTGlyphPen(None); glyphs['.notdef']=pen.glyph()
for i,n in enumerate(names):
    s=open(os.path.join(src,n+'.svg')).read()
    ds=re.findall(r' d="([^"]+)"',s)
    p=pathops.Path()
    for d in ds:
        q=pathops.Path(); parse_path(d,q.getPen()); p=pathops.op(p,q,pathops.PathOp.UNION)
    p.simplify()
    tp=TTGlyphPen(None)
    p.draw(TransformPen(Cu2QuPen(tp,1.0,reverse_direction=True),(k,0,0,-k,0,UPM)))
    g='i_'+n; order.append(g); glyphs[g]=tp.glyph(); cp=0xE000+i; cmap[cp]=g; mapping[n]=hex(cp)
fb=FontBuilder(UPM,isTTF=True); fb.setupGlyphOrder(order); fb.setupCharacterMap(cmap); fb.setupGlyf(glyphs)
fb.setupHorizontalMetrics({g:(UPM,0) for g in order}); fb.setupHorizontalHeader(ascent=UPM,descent=0)
fb.setupNameTable({'familyName':'RemembrewIcons','styleName':'Regular'}); fb.setupOS2(sTypoAscender=UPM,sTypoDescender=0,usWinAscent=UPM,usWinDescent=0); fb.setupPost()
fb.save(out); json.dump(mapping,open(mapout,'w'),indent=1); print(mapping)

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
order=['.notdef']; glyphs={}; lsb={'.notdef':0}; cmap={}; mapping={}
pen=TTGlyphPen(None); glyphs['.notdef']=pen.glyph()
for i,n in enumerate(names):
    s=open(os.path.join(src,n+'.svg')).read()
    ds=re.findall(r' d="([^"]+)"',s)
    p=pathops.Path()
    for d in ds:
        q=pathops.Path(); parse_path(d,q.getPen()); p=pathops.op(p,q,pathops.PathOp.UNION)
    p.simplify()
    # Centre the drawing in the 24x24 box (bounding box centre at 12,12), like Material.
    x0,y0,x1,y1=p.bounds; dx=12-(x0+x1)/2; dy=12-(y0+y1)/2
    tp=TTGlyphPen(None)
    p.draw(TransformPen(Cu2QuPen(tp,1.0,reverse_direction=True),(k,0,0,-k,k*dx,UPM-k*dy)))
    g='i_'+n; order.append(g); glyphs[g]=tp.glyph(); glyphs[g].recalcBounds(None)
    lsb[g]=glyphs[g].xMin; cp=0xE000+i; cmap[cp]=g; mapping[n]=hex(cp)
fb=FontBuilder(UPM,isTTF=True); fb.setupGlyphOrder(order); fb.setupCharacterMap(cmap); fb.setupGlyf(glyphs)
# lsb must equal xMin, or FreeType (Android) shifts the glyph to the left edge.
fb.setupHorizontalMetrics({g:(UPM,lsb[g]) for g in order}); fb.setupHorizontalHeader(ascent=UPM,descent=0)
fb.setupNameTable({'familyName':'RemembrewIcons','styleName':'Regular'}); fb.setupOS2(sTypoAscender=UPM,sTypoDescender=0,usWinAscent=UPM,usWinDescent=0); fb.setupPost()
fb.save(out); json.dump(mapping,open(mapout,'w'),indent=1); print(mapping)

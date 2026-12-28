import sys,math,zlib; sys.path.insert(0,'tools/art')
from concurrent.futures import ProcessPoolExecutor
import run_map_layout as plan, run_map_proof as proof
from PIL import Image,ImageDraw,ImageFont
OUT=sys.argv[1]; ROUTE=sys.argv[2]
CASES={'No levels':[],
 '1 level':[('Calves',47,48,.3)],
 '5 levels':[('Endurance',61,63,.62),('Calves',47,49,.22),('Quads',52,53,.88)],
 '15 levels':[('Endurance',20,26,.62),('Calves',18,22,.2),('Quads',19,21,.8),('Conditioning',15,17,.42),('Hamstrings',14,15,.95)],
 '25 levels, a first ever run':[('Endurance',1,11,.62),('Calves',1,6,.2),('Quads',1,5,.8),('Conditioning',1,4,.42),('Hamstrings',1,4,.95)]}
def tall(n): return min(150,46+30*math.sqrt(n))
def one(k):
    want=CASES[k]; plan.NAME_BOX=(168.0,62.0); plan.LEVEL_REACH=230.0; placed=[]
    def place(self,levels):
        names=['pyramid','fan','scar','crown','headland','bluff']; self.rng.shuffle(names)
        for w in sorted(want,key=lambda w:w[1]-w[2]):
            m=self.way.metres[-1]*w[3]; here=self.way.point(m); best=None
            for f in (1,.96):
                for name in names:
                    s=tall(w[2]-w[1])*f/plan.drawings()[name]['tall']
                    if s>290 or s>2.6*plan.drawings()[name]['wide']: continue
                    if any(l.rock.name==name for l in self.levels): continue
                    for ring in range(50,360,14):
                        if best and ring>=best[0]: break
                        for turn in range(0,360,15):
                            x=here[0]+ring*math.cos(math.radians(turn)); y=here[1]+ring*math.sin(math.radians(turn))+s*.3
                            l=self._level(m,here,plan.Piece('mountain',name,x,y,s))
                            if l: best=(ring,l,f); break
                if best: break
            if best: self.levels.append(best[1]); placed.append((w,round(best[2],2)))
    plan._Land.place_levels=place
    def level(self,pic,l,name,number,reached):
        w=next(w for w,_ in placed if abs(self.way.metres[-1]*w[3]-l.metres)<1e-6); base(self,pic,l,w[0],f'{w[1]} to {w[2]}' if w[2]-w[1]>1 else w[2],reached)
    base=proof.Map._level; proof.Map._level=level
    way=plan.road(plan.demo_routes()[ROUTE]); seed=zlib.crc32(ROUTE.encode())%1000
    land=plan.arrange(way,seed,[0]); proof.LEVELS=[('',0)]*6
    pic=proof.Map(proof.Art(),way,land,seed).draw(way.metres[-1],proof.LEVELS,(800,632))
    return k,pic,len(want),placed,plan.faults(way,land)
if __name__=='__main__':
    with ProcessPoolExecutor(5) as e: r=list(e.map(one,CASES))
    for k,p,n,pl,f in r: print(k,'| wanted',n,'placed',len(pl),[x[1] for x in pl],f[:3])
    proof.save(proof.framed([(k,p) for k,p,*_ in r],2),__import__('pathlib').Path(OUT))

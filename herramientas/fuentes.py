# SPDX-FileCopyrightText: 2026 KnX
# SPDX-License-Identifier: GPL-3.0-or-later
# Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import sys
from fontTools.ttLib import TTFont
from fontTools import subset
from fontTools.varLib import instancer
# Uso: fuentes.py <carpeta con las fuentes originales> <material_fonts de Flutter> [--documentos: solo las de las letras en Word]
F=sys.argv[1]+'/'; M=sys.argv[2]+'/'; A=__file__.rsplit('/',2)[0]+'/app/'; O=A+'assets/fuentes/'
U=set(range(0x20,0x7f))|set(range(0xa0,0x180))|{0x2010,0x2011,0x2013,0x2014,0x2018,0x2019,0x201a,0x201c,0x201d,0x201e,0x2020,0x2022,0x2026,0x2030,0x2039,0x203a,0x20ac,0x2122,0x2212,0x2190,0x2191,0x2192,0x2193,0x2194,0x2195,0x2260,0x2264,0x2265,0x25a0,0x25cb,0x25cf,0x2605,0x2606,0x2669,0x266a,0x266b,0x266c,0x266d,0x266e,0x266f,0x2713,0x2717,0x2460,0x2461,0x2462,0x2463,0x2464,0x2465,0x2466,0x2467,0x2468}
U-={0xad,0x149,0x17f}
E={'R':'Regular','B':'Bold','I':'Italic','BI':'BoldItalic'}
fams={'normal':(M+'Roboto-%s.ttf','R B I BI'),'estrecha':(M+'RobotoCondensed-%s.ttf','R B I BI'),'clasica':(F+'Tinos-%s.ttf','R B I BI'),'infantil':(F+'ComicNeue-%s.ttf','R B I BI'),'maquina':(F+'CourierPrime-%s.ttf','R B I BI')}
def guarda(f,cs,n):
    o=subset.Options(); o.layout_features=[]; o.hinting=False; o.notdef_outline=True; o.name_IDs=[0,1,2,3,4,5,6,13,14]; o.drop_tables+=['FFTM','DSIG']
    s=subset.Subsetter(o); s.populate(unicodes=cs); s.subset(f); f.save(O+n+'.ttf')
def documentos():
    # Las de las letras en Word, con los mismos anchos que las suyas: Carlito (Calibri) y Arimo (Arial). Los acordes no se mueven.
    tot={}
    for e in E:
        fs={'calibri':TTFont(F+'Carlito-%s.ttf'%E[e]),'arial':instancer.instantiateVariableFont(TTFont(F+('Arimo-I.ttf' if 'I' in e else 'Arimo.ttf')),{'wght':700 if 'B' in e else 400})}
        for k,f in fs.items():
            cs=U&set(f.getBestCmap()); tot[k]=U-cs; guarda(f,cs,k+'-'+e)
    return tot
if '--documentos' in sys.argv:
    si=set(TTFont(O+'simbolos-R.ttf').getBestCmap())
    print({k:[hex(c) for c in v-si] for k,v in documentos().items()}); sys.exit()
faltan={}
dj=set(TTFont(F+'DejaVuSans.ttf').getBestCmap())
print('no en DejaVu',[hex(c) for c in U-dj])
for k,(p,es) in fams.items():
    fs={e:TTFont(p%E[e]) for e in es.split()}
    cs=set(U)
    for f in fs.values(): cs&=set(f.getBestCmap())
    faltan[k]=U-cs
    for e,f in fs.items(): guarda(f,cs,k+'-'+e)
cs=None
for e,w in (('R',400),('B',700)):
    f=instancer.instantiateVariableFont(TTFont(F+'Caveat.ttf'),{'wght':w}); cs=U&set(f.getBestCmap()); faltan['mano']=U-cs; guarda(f,cs,'mano-'+e)
tot=set().union(*faltan.values()); guarda(TTFont(F+'DejaVuSans.ttf'),tot|{0x2610,0x2611},'simbolos-R') # y las casillas de las listas de las notas
def esc(s): return ''.join('\\u%04x'%c for c in sorted(s))
print({k:len(v) for k,v in faltan.items()})
with open(A+'lib/cobertura.dart','w') as h:
    h.write('// Hecho con herramientas/fuentes.py: no se cambia a mano.\n\n/// Lo que se puede escribir en una caja de texto: lo que está en las fuentes incluidas.\nconst escribibles = <int>{%s};\n\n/// Lo que le falta a cada fuente y sale de «simbolos».\nconst faltan = <String, Set<int>>{\n%s};\n'%(', '.join(hex(c) for c in sorted(U)),''.join("  '%s': {%s},\n"%(k,', '.join(hex(c) for c in sorted(v))) for k,v in faltan.items())))

# SPDX-FileCopyrightText: 2026 KnX
# SPDX-License-Identifier: GPL-3.0-or-later
# Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

# Genera lib/sellos_datos.dart con los signos de Bravura (OFL).
from fontTools.ttLib import TTFont
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.boundsPen import BoundsPen
import os
import sys; S=sys.argv[1]  # carpeta con bravura.otf
salida=os.path.join(os.path.dirname(os.path.abspath(__file__)),'../app/lib/sellos_datos.dart')
f=TTFont(S+'/bravura.otf'); cm=f.getBestCmap(); gs=f.getGlyphSet(); em=f['head'].unitsPerEm/4
G=[('Dedos y cuerdas',[('d0','Cuerda al aire o dedo 0',0xED10),('d1','Dedo 1',0xED11),('d2','Dedo 2',0xED12),('d3','Dedo 3',0xED13),('d4','Dedo 4',0xED14),('d5','Dedo 5',0xED15),
 ('dp','Pulgar (p)',0xED17),('di','Índice (i)',0xED19),('dm','Medio (m)',0xED1A),('da','Anular (a)',0xED1B),
 ('c1','Cuerda 1',0xE834),('c2','Cuerda 2',0xE835),('c3','Cuerda 3',0xE836),('c4','Cuerda 4',0xE837),('c5','Cuerda 5',0xE838),('c6','Cuerda 6',0xE839)]),
('Arco',[('abajo','Arco abajo',0xE610),('arriba','Arco arriba',0xE612),('armonico','Armónico',0xE614),('pulgar','Posición de pulgar',0xE624),
 ('pizzIzq','Pizzicato de mano izquierda',0xE633),('pizzBartok','Pizzicato Bartók',0xE631),('sordina','Poner sordina',0xE616),('sinSordina','Quitar sordina',0xE617)]),
('Viento',[('respira','Respiración',0xE4CE),('respiraV','Respiración (marca)',0xE4CF),('cesura','Cesura',0xE4D1),('abierto','Abierto',0xE5E7),('tapado','Tapado',0xE5E5),
 ('frulato1','Trémolo o doble picado',0xE220),('frulato2','Trémolo o triple picado',0xE221),('frulato','Frulato',0xE222)]),
('Articulación',[('picado','Picado',0xE4A2),('picadisimo','Picadísimo',0xE4A6),('tenuto','Tenuto',0xE4A4),('acento','Acento',0xE4A0),('marcato','Marcato',0xE4AC),('tenutoPicado','Picado ligado',0xE4B2),
 ('calderon','Calderón',0xE4C0),('calderonCorto','Calderón corto',0xE4C4),('calderonLargo','Calderón largo',0xE4C6)]),
('Matices',[('ppp','Pianississimo',0xE52A),('pp','Pianissimo',0xE52B),('p','Piano',0xE520),('mp','Mezzopiano',0xE52C),('mf','Mezzoforte',0xE52D),('f','Forte',0xE522),('ff','Fortissimo',0xE52F),('fff','Fortississimo',0xE530),
 ('fp','Fortepiano',0xE534),('sf','Sforzando',0xE536),('sfz','Sforzato',0xE539)]),
('Adornos',[('trino','Trino',0xE566),('trinoCorto','Trino corto',0xE56C),('mordente','Mordente',0xE56D),('grupeto','Grupeto',0xE567)]),
('Alteraciones',[('bemol','Bemol',0xE260),('becuadro','Becuadro',0xE261),('sostenido','Sostenido',0xE262),('dobleSostenido','Doble sostenido',0xE263),('dobleBemol','Doble bemol',0xE264)]),
('Repetición',[('segno','Segno',0xE047),('coda','Coda',0xE048),('dc','Da capo',0xE046),('ds','Dal segno',0xE045),('repIzq','Empieza la repetición',0xE040),('repDer','Acaba la repetición',0xE041)]),
('Figuras y silencios',[('redonda','Redonda',0xE1D2),('blanca','Blanca',0xE1D3),('negra','Negra',0xE1D5),('corchea','Corchea',0xE1D7),('semicorchea','Semicorchea',0xE1D9),
 ('silBlanca','Silencio de blanca',0xE4E4),('silNegra','Silencio de negra',0xE4E5),('silCorchea','Silencio de corchea',0xE4E6),('silSemi','Silencio de semicorchea',0xE4E7)]),
]
n=lambda v:('%.3f'%v).rstrip('0').rstrip('.') or '0'
out=["// Hecho con herramientas/sellos.py a partir de la fuente Bravura (SIL Open Font License 1.1). No se cambia a mano.","part of 'sellos.dart';","","const _datos = <(String, List<(String, String, double, double, String)>)>["]
k=0
for g,l in G:
    out.append(f"  ('{g}', [")
    for id,nom,c in l:
        assert c in cm,(id,hex(c)); gl=gs[cm[c]]
        b=BoundsPen(gs); gl.draw(b); x0,y0,x1,y1=b.bounds; w,h=x1-x0,y1-y0
        P=lambda p:f"{n((p[0]-x0)/w)} {n((y1-p[1])/h)}"
        p=DecomposingRecordingPen(gs); gl.draw(p); s=[]
        for op,a in p.value:
            if op=='moveTo': s.append('M'+P(a[0]))
            elif op=='lineTo': s.append('L'+P(a[0]))
            elif op=='curveTo':
                assert len(a)==3; s.append('C'+' '.join(map(P,a)))
            elif op=='closePath': pass
            else: raise Exception(op)
        out.append(f"    ('{id}', '{nom}', {n(w/em)}, {n(h/em)}, '{''.join(s)}'),"); k+=1
    out.append("  ]),")
out.append("];")
open(salida,'w').write('\n'.join(out)+'\n'); print(k,'sellos')

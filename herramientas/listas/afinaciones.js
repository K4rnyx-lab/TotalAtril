// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// El Word para comprobar las afinaciones: NODE_PATH=$(npm root -g) node afinaciones.js salida.docx X.json
const D=require('docx'),fs=require('fs');const d=JSON.parse(fs.readFileSync(process.argv[3]));
const {Paragraph,TextRun,Table,TableRow,TableCell,WidthType,ShadingType,BorderStyle,AlignmentType,HeadingLevel,VerticalAlign,HeightRule}=D;
const F='Arial',AZ='0057B8',W=14838,L=2238;
const tr=(s,o={})=>s.split('**').map((t,i)=>new TextRun({text:t,font:F,size:22,...o,bold:o.bold||i%2==1}));
const p=(s,o={},r={})=>new Paragraph({spacing:{before:0,after:80},...o,children:tr(s,r)});
const b={style:BorderStyle.SINGLE,size:4,color:'B8C4D6'},bs={top:b,bottom:b,left:b,right:b,insideHorizontal:b,insideVertical:b};
const cel=(w,t,sh,r={},o={},al='center',kn=true)=>new TableCell({...o,width:{size:w,type:WidthType.DXA},verticalAlign:VerticalAlign.CENTER,shading:sh?{type:ShadingType.CLEAR,fill:sh}:undefined,margins:{top:50,bottom:50,left:70,right:70},
  children:[new Paragraph({keepNext:kn,alignment:al,spacing:{before:0,after:0},run:{font:F,size:22,color:'000000'},children:t?tr(t,r):[]})]});
function tabla(nombre,cuerda,cols,vacia){
  const n=cols.length,w=Math.floor((W-L)/n),ws=[W-w*n,...cols.map(()=>w)];
  const fila=(t,f,sh,r,alto,sh0='EAF1FB')=>new TableRow({cantSplit:true,height:alto?{value:alto,rule:HeightRule.ATLEAST}:undefined,children:[cel(ws[0],t,sh0,{bold:true,color:sh0==AZ?'FFFFFF':AZ,size:20},{},'left'),...cols.map((c,i)=>cel(w,f(c),sh,r))]});
  return new Table({width:{size:W,type:WidthType.DXA},columnWidths:ws,borders:bs,rows:[
    fila(cuerda?'Cuerda':'Nota',c=>c.e||' ',AZ,{bold:true,color:'FFFFFF',size:20},0,AZ),
    ...(vacia?[]:[fila('En el afinador',c=>`${c.nota} ${c.i}`,null,{bold:true,size:24}),
    fila('Índice franco‑belga',c=>`${c.nota} ${c.f}`,null,{size:20,color:'555555'}),
    fila('Hz con La = 440',c=>c.hz,null,{size:18,color:'555555'})]),
    fila(vacia?'Nota e índice':'La tuya',()=>'','FFF8D6',{},560),
    new TableRow({cantSplit:true,height:{value:420,rule:HeightRule.ATLEAST},children:[cel(ws[0],'Observaciones','EAF1FB',{bold:true,color:AZ,size:20},{},'left',false),cel(W-ws[0],'','FFF8D6',{},{columnSpan:n},'left',false)]})]});
}
const cu=[p('Afinaciones del afinador de TotalAtril',{heading:HeadingLevel.TITLE},{size:38,bold:true,color:AZ}),
 ...[
 'En **«La tuya»**, escribe **«bien»** en la primera casilla si todo coincide. Si no, escribe la nota y su índice solo en las casillas que cambien: por ejemplo, **Sol 3**.',
 'Las cuerdas van **de aguda a grave**, desde la 1.ª. Los instrumentos de viento, **de grave a agudo**: primero los bordones y después la escala.',
 'Usa el **índice internacional**, en el que el La de 440 Hz es **La 4**. Si prefieres el franco‑belga (La 3 = 440), dilo en la casilla de abajo y úsalo en todo el documento.',
 'Para las notas que no van justas con el afinador, añade cuánto se apartan: por ejemplo, **Sol 4, −15 cents**.',
 '**Por comprobar**: no encontré una afinación segura. Son las que más falta hace que mires.',
 'El afinador escribe siempre **Sol♯** y **Do♯**, aunque en tu instrumento se llamen La♭ o Re♭: es el mismo sonido y no hace falta corregirlo.',
 'Si falta una cuerda o una nota, o sobra alguna, ponlo en Observaciones.'].map(x=>new Paragraph({numbering:{reference:'pt',level:0},spacing:{before:0,after:60},children:tr(x)}))];
const c2=[5238,9600];
cu.push(p('',{spacing:{after:60}}),new Table({width:{size:W,type:WidthType.DXA},columnWidths:c2,borders:bs,rows:['¿Qué índice has usado? Internacional o franco‑belga','¿Con qué La afinas? 440, 442…'].map(x=>new TableRow({cantSplit:true,height:{value:440,rule:HeightRule.ATLEAST},children:[cel(c2[0],x,'EAF1FB',{bold:true,color:AZ,size:20},{},'left',false),cel(c2[1],'','FFF8D6',{},{},'left',false)]}))}));
let num=0;
for(const i of d) if(!i.cuerda){const t=i.notas.findIndex(x=>x.e==='Tónica');i.notas.forEach((x,k)=>{if(!x.e) x.e=k-t===7?'Octava':`${k-t+1}.ª`;});}
const h1=(t,salto)=>new Paragraph({heading:HeadingLevel.HEADING_1,pageBreakBefore:salto,children:[new TextRun({text:t})]});
const h2=t=>new Paragraph({heading:HeadingLevel.HEADING_2,children:[new TextRun({text:t})]});
for(const [t,f] of [['Tradicionales de cuerda',i=>i.cuerda&&i.t],['Otros de cuerda',i=>i.cuerda&&!i.t],['Tradicionales de viento',i=>!i.cuerda&&i.t],['Otros de viento',i=>!i.cuerda&&!i.t]]){
  cu.push(h1(t,true));
  for(const i of d.filter(f)){cu.push(h2(`${++num}. ${i.n}${i.pc?' · por comprobar':''}`),tabla(i.n,i.cuerda,i.cuerda?[...i.notas].reverse():i.notas));}
}
cu.push(h1('Los que falten',true),p('Si quieres que venga de fábrica algún otro, pon aquí su nombre y su afinación.',{keepNext:true}));
const vac=(c,n)=>Array.from({length:n},(_,k)=>({e:c?`${k+1}ª`:''}));
for(const [c,n] of [[true,6],[true,6],[false,12],[false,12]]) cu.push(h2(`${c?'De cuerda':'De viento'}: ______________________________`),tabla('',c,vac(c,n),true));
const h=(s,be,af,c=AZ)=>({run:{font:F,size:s,bold:true,color:c},paragraph:{spacing:{before:be,after:af},keepNext:true}});
const doc=new D.Document({creator:'TotalAtril',title:'Afinaciones del afinador de TotalAtril',styles:{default:{document:{run:{font:F,size:22,language:{value:'es-ES'}}},title:h(38,0,120),heading1:h(30,0,80),heading2:h(24,220,80,'222222')}},
 numbering:{config:[{reference:'pt',levels:[{level:0,format:D.LevelFormat.BULLET,text:'•',style:{paragraph:{indent:{left:400,hanging:260}}}}]}]},
 sections:[{properties:{page:{size:{width:11906,height:16838,orientation:D.PageOrientation.LANDSCAPE},margin:{top:850,bottom:850,left:1000,right:1000}}},footers:{default:new D.Footer({children:[new Paragraph({alignment:'center',children:[new TextRun({font:F,size:18,color:'777777',children:['Afinaciones de TotalAtril · página ',D.PageNumber.CURRENT]})]})]})},children:cu}]});
D.Packer.toBuffer(doc).then(x=>fs.writeFileSync(process.argv[2],x));

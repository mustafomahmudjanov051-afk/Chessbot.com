```html
<!DOCTYPE html>
<html lang="uz">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Shahmat</title>
<script src="https://cdn.jsdelivr.net/npm/@tailwindcss/browser@4"></script>
<style>
body { background:#0a0a0a; color:white; font-family:Arial,sans-serif; }
#board button {
  font-family:"Segoe UI Symbol","Apple Symbols","Noto Sans Symbols 2",serif;
}
@media(prefers-reduced-motion:reduce) {
  #board button { transition:none!important; }
}
</style>
</head>
<body class="min-h-screen bg-neutral-950 text-neutral-100">

<main class="mx-auto flex max-w-6xl flex-col items-center gap-6 px-4 py-10">

<header class="text-center">
<h1 class="text-4xl font-bold">♟ Shahmat</h1>
<p id="role-text" class="mt-2 text-neutral-400"></p>
<p id="nick-text" class="mt-1 text-green-400"></p>
</header>

<div class="w-full max-w-[480px]">
<p class="mb-2 text-sm text-neutral-400">Bot darajasi</p>
<div class="grid grid-cols-3 gap-2">
<button data-level="easy" class="level">Oson</button>
<button data-level="medium" class="level active">O'rtacha</button>
<button data-level="hard" class="level">Qiyin</button>
</div>
</div>

<p id="status" class="rounded-full bg-neutral-900 px-4 py-2 text-center"></p>

<div class="w-full max-w-[480px]">
<p class="mb-2 text-sm text-neutral-400">Vaqt nazorati</p>
<div class="grid grid-cols-3 gap-2">
<button data-tc="1:0" class="tc">1 daq</button>
<button data-tc="3:0" class="tc">3 daq</button>
<button data-tc="3:2" class="tc">3 + 2</button>
<button data-tc="5:0" class="tc">5 daq</button>
<button data-tc="10:0" class="tc active">10 daq</button>
<button data-tc="15:10" class="tc">15 + 10</button>
</div>
</div>

<div id="clocks" class="grid w-full max-w-[480px] grid-cols-2 gap-3">
<div id="clock-player" class="rounded-xl bg-neutral-900 p-3 text-center">
<p>Siz</p><p id="clock-player-time" class="text-2xl font-bold">10:00</p>
</div>
<div id="clock-bot" class="rounded-xl bg-neutral-900 p-3 text-center">
<p>Bot</p><p id="clock-bot-time" class="text-2xl font-bold">10:00</p>
</div>
</div>

<div id="board" class="grid w-full max-w-[480px] grid-cols-8 overflow-hidden rounded-xl shadow-2xl"></div>

<div class="flex flex-wrap justify-center gap-3">
<button id="restart-btn" class="action">Yangi o'yin</button>
<button id="hint-btn" class="action">💡 Podskazka</button>
<button id="friend-btn" class="action">Do'st qo'shish</button>
</div>

<section id="friends-section" class="hidden w-full max-w-md rounded-xl bg-neutral-900 p-5">
<h2 class="text-xl font-bold">Do'stlar</h2>
<form id="friend-form" class="mt-3 flex gap-2">
<input id="friend-input" maxlength="20" placeholder="Do'stingiz nikneyimi" class="min-w-0 flex-1 rounded-lg bg-neutral-800 p-3">
<button class="action">Qo'shish</button>
</form>
<p id="friend-error" class="mt-2 text-red-400"></p>
<ul id="friends-list" class="mt-3 space-y-2"></ul>
</section>

</main>

<dialog id="nick-dialog" class="m-auto w-[min(90vw,400px)] rounded-xl bg-neutral-900 p-6 text-white backdrop:bg-black/70">
<form id="nick-form" class="flex flex-col gap-4">
<h2 class="text-xl font-bold">Nikneymingizni kiriting</h2>
<input id="nick-input" required maxlength="20" placeholder="Masalan: Mustafo" class="rounded-lg bg-neutral-800 p-3">
<button class="action">Saqlash</button>
</form>
</dialog>

<style>
.level,.tc {
padding:12px 5px;
border-radius:9px;
background:#171717;
color:#ddd;
font-weight:bold;
cursor:pointer;
}
.active {background:#dc2626!important;color:white!important;}
.action {
background:#dc2626;
color:white;
padding:12px 18px;
border-radius:10px;
font-weight:bold;
cursor:pointer;
}
#board button {aspect-ratio:1;position:relative;display:flex;align-items:center;justify-content:center;cursor:pointer;}
.light {background:#e5e7eb;color:#111;}
.dark {background:#166534;color:#111;}
.piece {font-size:clamp(25px,7vw,48px);line-height:1;}
.dot {position:absolute;width:20%;height:20%;border-radius:50%;background:#dc2626aa;}
.capture {position:absolute;inset:5%;border:4px solid #dc2626aa;border-radius:50%;}
.selected {box-shadow:inset 0 0 0 4px #ef4444;}
.last {background:#65a30d!important;}
#nick-dialog::backdrop {background:#000b;}
</style>

<script>
const GLYPH={wK:'♚',wQ:'♛',wR:'♜',wB:'♝',wN:'♞',wP:'♟',bK:'♚',bQ:'♛',bR:'♜',bB:'♝',bN:'♞',bP:'♟'};
const ORTH=[[1,0],[-1,0],[0,1],[0,-1]];
const DIAG=[[1,1],[1,-1],[-1,1],[-1,-1]];
const ALL=[...ORTH,...DIAG];
const KNIGHT=[[2,1],[2,-1],[-2,1],[-2,-1],[1,2],[1,-2],[-1,2],[-1,-2]];
const VALUE={P:100,N:320,B:330,R:500,Q:900,K:0};
const $=id=>document.getElementById(id);
let level='medium',player='w',game,selected=null,last=null,busy=false,hint=null;
let tc={minutes:10,inc:0},clock={w:600000,b:600000},started=false,timeout=null;
let nick=localStorage.getItem('shahmat_nick')||'';
let friends=JSON.parse(localStorage.getItem('shahmat_friends')||'[]');

function initial(){
let b=Array.from({length:8},()=>Array(8).fill(null));
let back=['R','N','B','Q','K','B','N','R'];
for(let c=0;c<8;c++){b[0][c]='b'+back[c];b[1][c]='bP';b[6][c]='wP';b[7][c]='w'+back[c];}
return {board:b,turn:'w',castle:{wK:true,wQ:true,bK:true,bQ:true},ep:null};
}
function bounds(r,c){return r>=0&&r<8&&c>=0&&c<8;}
function attacked(b,r,c,by){
let pr=by==='w'?r+1:r-1;
for(let dc of [-1,1])if(bounds(pr,c+dc)&&b[pr][c+dc]===by+'P')return true;
for(let [dr,dc] of KNIGHT){let nr=r+dr,nc=c+dc;if(bounds(nr,nc)&&b[nr][nc]===by+'N')return true;}
for(let [dr,dc] of ALL){let nr=r+dr,nc=c+dc;if(bounds(nr,nc)&&b[nr][nc]===by+'K')return true;}
for(let [dirs,types] of [[DIAG,['B','Q']],[ORTH,['R','Q']]]){
for(let [dr,dc] of dirs){let nr=r+dr,nc=c+dc;while(bounds(nr,nc)){let p=b[nr][nc];if(p){if(p[0]===by&&types.includes(p[1]))return true;break;}nr+=dr;nc+=dc;}}
}
return false;
}
function king(b,color){for(let r=0;r<8;r++)for(let c=0;c<8;c++)if(b[r][c]===color+'K')return [r,c];return null;}
function check(b,color){let k=king(b,color);return k?attacked(b,...k,color==='w'?'b':'w'):false;}
function move(fr,fc,tr,tc,x={}){return {from:[fr,fc],to:[tr,tc],...x};}
function pseudo(s,color){
let {board:b,castle,ep}=s,enemy=color==='w'?'b':'w',out=[];
for(let r=0;r<8;r++)for(let c=0;c<8;c++){
let p=b[r][c];if(!p||p[0]!==color)continue;
let t=p[1];
if(t==='P'){
let d=color==='w'?-1:1,start=color==='w'?6:1,promo=color==='w'?0:7,nr=r+d;
if(bounds(nr,c)&&!b[nr][c]){
out.push(move(r,c,nr,c,{promo:nr===promo}));
let n2=r+2*d;if(r===start&&!b[n2][c])out.push(move(r,c,n2,c));
}
for(let dc of [-1,1]){
let nc=c+dc;if(!bounds(nr,nc))continue;
if(b[nr][nc]&&b[nr][nc][0]===enemy)out.push(move(r,c,nr,nc,{promo:nr===promo}));
else if(ep&&ep[0]===nr&&ep[1]===nc)out.push(move(r,c,nr,nc,{ep:true}));
}
}else if(t==='N'||t==='K'){
for(let [dr,dc] of (t==='N'?KNIGHT:ALL)){
let nr=r+dr,nc=c+dc;if(bounds(nr,nc)&&(!b[nr][nc]||b[nr][nc][0]===enemy))out.push(move(r,c,nr,nc));
}
if(t==='K'){
let row=color==='w'?7:0;
if(r===row&&c===4&&!attacked(b,row,4,enemy)){
if(castle[color+'K']&&!b[row][5]&&!b[row][6]&&b[row][7]===color+'R'&&!attacked(b,row,5,enemy)&&!attacked(b,row,6,enemy))out.push(move(row,4,row,6,{castle:'K'}));
if(castle[color+'Q']&&!b[row][1]&&!b[row][2]&&!b[row][3]&&b[row][0]===color+'R'&&!attacked(b,row,3,enemy)&&!attacked(b,row,2,enemy))out.push(move(row,4,row,2,{castle:'Q'}));
}
}
}else{
let dirs=t==='B'?DIAG:t==='R'?ORTH:ALL;
for(let [dr,dc] of dirs){let nr=r+dr,nc=c+dc;while(bounds(nr,nc)){if(!b[nr][nc])out.push(move(r,c,nr,nc));else{if(b[nr][nc][0]===enemy)out.push(move(r,c,nr,nc));break;}nr+=dr;nc+=dc;}}
}
}
return out;
}
function apply(s,m){
let b=s.board.map(row=>row.slice()),[fr,fc]=m.from,[tr,tc]=m.to,p=b[fr][fc],color=p[0],type=p[1];
b[fr][fc]=null;if(m.ep)b[fr][tc]=null;
if(m.castle==='K'){b[fr][5]=b[fr][7];b[fr][7]=null;}
if(m.castle==='Q'){b[fr][3]=b[fr][0];b[fr][0]=null;}
b[tr][tc]=m.promo?color+'Q':p;
let castle={...s.castle};
if(type==='K'){castle[color+'K']=false;castle[color+'Q']=false;}
let corners={'7,0':'wQ','7,7':'wK','0,0':'bQ','0,7':'bK'};
for(let key of [`${fr},${fc}`,`${tr},${tc}`])if(corners[key])castle[corners[key]]=false;
let ep=type==='P'&&Math.abs(tr-fr)===2?[(fr+tr)/2,fc]:null;
return {board:b,turn:color==='w'?'b':'w',castle,ep};
}
function legal(s){return pseudo(s,s.turn).filter(m=>!check(apply(s,m).board,s.turn));}
function evaluate(b,color){
let score=0;
for(let r=0;r<8;r++)for(let c=0;c<8;c++){let p=b[r][c];if(!p)continue;let center=7-Math.abs(r-3.5)-Math.abs(c-3.5);let pos=p[1]==='P'?center*2:['N','B'].includes(p[1])?center*3:0;score+=(p[0]===color?1:-1)*(VALUE[p[1]]+pos);}
return score;
}
function search(s,depth,color){
if(depth===0)return evaluate(s.board,color);
let moves=legal(s);
if(!moves.length)return check(s.board,s.turn)?(s.turn===color?-100000:100000):0;
let best=s.turn===color?-Infinity:Infinity;
for(let m of moves){let v=search(apply(s,m),depth-1,color);best=s.turn===color?Math.max(best,v):Math.min(best,v);}
return best;
}
function botMove(){
let moves=legal(game);if(!moves.length)return null;
if(level==='easy')return moves[Math.floor(Math.random()*moves.length)];
let best=-Infinity,choices=[],depth=level==='hard'?2:1;
for(let m of moves){let v=search(apply(game,m),depth,game.turn);if(v>best){best=v;choices=[m];}else if(v===best)choices.push(m);}
return choices[Math.floor(Math.random()*choices.length)];
}
function over(){return timeout!==null||legal(game).length===0;}
function format(ms){let n=Math.ceil(ms/1000);return String(Math.floor(n/60)).padStart(2,'0')+':'+String(n%60).padStart(2,'0');}
function renderClocks(){
for(let [who,color] of [['player',player],['bot',player==='w'?'b':'w']]){
$(who==='player'?'clock-player-time':'clock-bot-time').textContent=format(clock[color]);
$(who==='player'?'clock-player':'clock-bot').style.outline=started&&game.turn===color&&!over()?'2px solid #8b5cf6':'none';
}
}
function resetClock(){clock={w:tc.minutes*60000,b:tc.minutes*60000};started=false;timeout=null;lastTick=Date.now();renderClocks();}
let lastTick=Date.now();
function tick(){
let now=Date.now();
if(started&&!over()&&nick){clock[game.turn]=Math.max(0,clock[game.turn]-(now-lastTick));if(clock[game.turn]===0)timeout=game.turn;}
lastTick=now;renderClocks();if(timeout)status();
}
function afterMove(color){started=true;clock[color]+=tc.inc*1000;}
function status(){
let moves=legal(game),isCheck=check(game.board,game.turn),s='';
if(timeout)s=timeout===player?'Vaqt tugadi! Bot yutdi.':'Vaqt tugadi! Siz yutdingiz!';
else if(!moves.length)s=isCheck?(game.turn===player?'Mat! Bot yutdi.':'Mat! Siz yutdingiz!'):'Pat! Durang.';
else if(busy)s="Bot o'ylamoqda...";
else s=isCheck?'Shohingiz xavf ostida!':`Sizning navbatingiz (${player==='w'?'oq':'qora'}).`;
$('status').textContent=s;
$('role-text').textContent=`Siz ${player==='w'?'oq':'qora'} donalar bilan o'ynaysiz.`;
}
function render(){
let el=$('board');el.innerHTML='';
let moves=selected?legal(game).filter(m=>m.from[0]===selected[0]&&m.from[1]===selected[1]):[];
for(let dr=0;dr<8;dr++)for(let dc=0;dc<8;dc++){
let r=player==='b'?7-dr:dr,c=player==='b'?7-dc:dc;
let sq=document.createElement('button');sq.dataset.r=r;sq.dataset.c=c;
sq.className=((r+c)%2?'dark':'light')+' '+(last&&last.some(x=>x[0]===r&&x[1]===c)?'last ':'')+(selected&&selected[0]===r&&selected[1]===c?'selected':'');
let p=game.board[r][c];
if(p){let span=document.createElement('span');span.className='piece '+(p[0]==='w'?'text-white drop-shadow-[0_2px_2px_#000]':'text-black');span.textContent=GLYPH[p];sq.appendChild(span);}
if(moves.some(m=>m.to[0]===r&&m.to[1]===c)){let dot=document.createElement('span');dot.className=p?'capture':'dot';sq.appendChild(dot);}
el.appendChild(sq);
}
}
function playerMove(m){
afterMove(game.turn);game=apply(game,m);last=[m.from,m.to];selected=null;hint=null;render();status();renderClocks();if(!over())botTurn();
}
function botTurn(){
busy=true;status();
setTimeout(()=>{
if(timeout)return;
let m=botMove();if(!m){busy=false;status();return;}
afterMove(game.turn);game=apply(game,m);last=[m.from,m.to];busy=false;render();status();renderClocks();
},400);
}
$('board').addEventListener('click',e=>{
let sq=e.target.closest('button');if(!sq||busy||over()||game.turn!==player)return;
let r=+sq.dataset.r,c=+sq.dataset.c;
if(selected){let m=legal(game).find(m=>m.from[0]===selected[0]&&m.from[1]===selected[1]&&m.to[0]===r&&m.to[1]===c);if(m){playerMove(m);return;}}
let p=game.board[r][c];selected=p&&p[0]===player?[r,c]:null;render();
});
$('restart-btn').onclick=()=>{
player=player==='w'?'b':'w';game=initial();selected=null;last=null;hint=null;busy=false;resetClock();render();status();if(player==='b')botTurn();
};
document.querySelectorAll('[data-level]').forEach(b=>b.onclick=()=>{
level=b.dataset.level;document.querySelectorAll('[data-level]').forEach(x=>x.classList.toggle('active',x===b));
});
document.querySelectorAll('[data-tc]').forEach(b=>b.onclick=()=>{
if(started)return;let [minutes,inc]=b.dataset.tc.split(':').map(Number);tc={minutes,inc};document.querySelectorAll('[data-tc]').forEach(x=>x.classList.toggle('active',x===b));resetClock();
});
$('hint-btn').onclick=()=>{
if(busy||over()||game.turn!==player)return;
let moves=legal(game),best=-Infinity,choices=[];
for(let m of moves){let v=search(apply(game,m),1,player);if(v>best){best=v;choices=[m];}else if(v===best)choices.push(m);}
hint=choices[Math.floor(Math.random()*choices.length)];selected=hint.from;render();
};
$('nick-form').onsubmit=e=>{
e.preventDefault();nick=$('nick-input').value.trim();if(!nick)return;
localStorage.setItem('shahmat_nick',nick);$('nick-dialog').close();$('nick-text').textContent='Salom, '+nick+'!';
};
$('nick-dialog').addEventListener('cancel',e=>{if(!nick)e.preventDefault();});
$('friend-btn').onclick=()=>$('friends-section').classList.toggle('hidden');
function renderFriends(){
$('friends-list').innerHTML='';
if(!friends.length){$('friends-list').textContent="Hali do'stlar yo'q.";return;}
friends.forEach(f=>{let li=document.createElement('li');li.className='rounded-lg bg-neutral-800 p-3';li.textContent=f;$('friends-list').appendChild(li);});
}
$('friend-form').onsubmit=e=>{
e.preventDefault();let name=$('friend-input').value.trim();
let error='';
if(!name)error='Nikneymni kiriting.';
else if(name.toLowerCase()===nick.toLowerCase())error="O'zingizni qo'sha olmaysiz.";
else if(friends.some(f=>f.toLowerCase()===name.toLowerCase()))error="Bu do'st allaqachon bor.";
if(error){$('friend-error').textContent=error;return;}
friends.push(name);localStorage.setItem('shahmat_friends',JSON.stringify(friends));$('friend-input').value='';$('friend-error').textContent='';renderFriends();
};
function newGame(){game=initial();selected=null;last=null;busy=false;resetClock();render();status();}
newGame();
$('nick-text').textContent=nick?'Salom, '+nick+'!':'';
renderFriends();
if(!nick)$('nick-dialog').showModal();
setInterval(tick,250);
</script>
</body>
</html>
```

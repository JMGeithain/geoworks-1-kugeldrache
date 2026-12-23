/* Rechenmodell von Kugeldrache: dieselbe Ganzzahl-Physik wie app/kugeldr.nasm.
 * Zwei Aufgaben: (1) ein Bot stellt die Steinhaerte jedes Levels ein und legt
 * die Schusszahl fuer drei Sterne fest (tools/make_levels.py), (2) der Test
 * vergleicht Kugel fuer Kugel mit dem 8086-Code im Emulator (tests/).
 * Einheiten: 1/32 Pixel, Ursprung = linke obere Ecke des Spielfelds.
 * Apache License 2.0, Copyright 2026 Johannes Moeller, Syhra */
#include <string.h>
#include <stdlib.h>
#define COLS 12
#define MAXROWS 12
#define NC (COLS*MAXROWS)
#define CW 1024
#define CH 768
#define FW (COLS*CW)
#define R 128
#define LY 9600
#define MAXB 60
#define NA 313
typedef short w;
typedef struct { w x,y,vx,vy; signed char st; w last; } Ball;      /* st 0 frei 1 fliegt 2 gelandet 3 faellt */
typedef struct {
  unsigned char type[NC],hp[NC],used[NC];
  w rows,shift,left,balls,tofire,ft,firet,flying,lx,newx,combo,extra,turn; unsigned short score;
  w vx0,vy0; Ball b[MAXB];
} G;
extern const w atab[NA][2];
static const signed char SX[6]={0,0,1,-1,1,-1}, SY[6]={0,0,-1,-1,1,1};

static void kill(G*g,int c0){
  int q[NC],n=0,h=0; q[n++]=c0; 
  while(h<n){ int c=q[h++],t=g->type[c]; g->type[c]=0; g->hp[c]=0; g->left--;
    if(g->combo<20) g->combo++;
    g->score+=10*g->combo;
    if(t==6){ int r=c/COLS,k=c%COLS;
      for(int a=r-1;a<=r+1;a++)for(int b=k-1;b<=k+1;b++){
        if(a<0||a>=g->rows||b<0||b>=COLS||a+g->shift<0)continue; int e=a*COLS+b;
        if(g->type[e]>=1&&g->type[e]<=6&&g->hp[e]){ g->hp[e]=0; q[n++]=e; } } }
  } }
static void dmg(G*g,int c){ if(--g->hp[c]==0) kill(g,c); }

static __thread int hsx,hsy;
/* 0 frei, 1 an einer Kante, 2 an einer Schraege */
static int hit(G*g,w nx,w ny,w ox,w oy,w vx,w vy,int ghost){
  int c0=(nx-R)>>10,c1=(nx+R-1)>>10,r0=(ny-R)/CH-g->shift,r1=(ny+R-1)/CH-g->shift,res=0;
  for(int r=r0;r<=r1;r++){ if(r<0||r>=g->rows)continue;
    for(int c=c0;c<=c1;c++){ int i=r*COLS+c,t=g->type[i]; if(!t||t>6)continue;
      if(t>=2&&t<=5){ w cx=c*CW+CW/2,cy=(r+g->shift)*CH+CH/2; int sx=SX[t],sy=SY[t];
        if(3*sx*(nx-cx)+4*sy*(ny-cy)>=5*R)continue;
        if(3*sx*(ox-cx)+4*sy*(oy-cy)>=5*R){ hsx=sx;hsy=sy;
          if(3*sx*vx+4*sy*vy>=0){ if(!res)res=3; continue; }
          if(res!=1)res=2; if(!ghost)dmg(g,i); continue; } }
      res=1; if(!ghost)dmg(g,i); } }
  return res; }
static w minv(w v){ return v>=0?(v<8?8:v):(v>-8?-8:v); }
static void hyp(Ball*b){ int d=3*hsx*b->vx+4*hsy*b->vy; b->vx-=hsx*(6*d)/25; b->vy-=hsy*(8*d)/25; b->vy=minv(b->vy); }
/* ein Teilschritt; 1 = gelandet */
int sub(G*g,Ball*b,int ghost){
  if(b->st==3){ b->y+=256; return b->y>=LY; }
  w nx=b->x+b->vx; int h;
  if(nx<R||nx>FW-R) b->vx=-b->vx;
  else if((h=hit(g,nx,b->y,b->x,b->y,b->vx,b->vy,ghost))){ if(h==1)b->vx=-b->vx; else if(h==2)hyp(b); }
  else b->x=nx;
  w ny=b->y+b->vy;
  if(ny<R) b->vy=-b->vy;
  else if((h=hit(g,b->x,ny,b->x,b->y,b->vx,b->vy,ghost))){ if(h==1)b->vy=-b->vy; else if(h==2)hyp(b); }
  else b->y=ny;
  if(b->vy>0&&b->y>=LY) return 1;
  if(!ghost){ int c=b->x>>10,r=b->y/CH-g->shift,i=r*COLS+c,t=(r>=0&&r<g->rows)?g->type[i]:0;
    if(t==7){ g->type[i]=0; g->extra++; }
    else if(t>=8){ if(b->last!=i){ b->last=i; g->used[i]=1;
        if(t==8){ for(int k=0;k<COLS;k++){int e=r*COLS+k; if(g->type[e]>=1&&g->type[e]<=6)dmg(g,e);} }
        else for(int k=0;k<g->rows;k++){ if(k+g->shift<0)continue; int e=k*COLS+c; if(g->type[e]>=1&&g->type[e]<=6)dmg(g,e);} } }
    else b->last=-1; }
  return 0; }
void shoot(G*g,int a){ g->vx0=atab[a][0]; g->vy0=atab[a][1]; g->tofire=g->balls; g->ft=0; g->firet=0; g->newx=-1; g->combo=0; g->extra=0; g->flying=0; g->turn++; memset(g->b,0,sizeof g->b); }
void recall(G*g){ g->tofire=0; for(int i=0;i<MAXB;i++) if(g->b[i].st==1) g->b[i].st=3; }
/* ein Schritt (1/36 s); 1 = alle Kugeln sind zurueck */
int step(G*g){
  if(g->tofire){ if(g->firet==0){ Ball*b=&g->b[g->balls-g->tofire]; b->x=g->lx;b->y=LY;b->vx=g->vx0;b->vy=g->vy0;b->st=1;b->last=-1; g->tofire--; g->flying++; g->firet=2; } g->firet--; }
  g->ft++; if(g->ft==900) recall(g);
  int n=g->ft>=216?6:3;
  for(int i=0;i<MAXB;i++){ Ball*b=&g->b[i]; if(b->st!=1&&b->st!=3)continue;
    for(int k=0;k<n;k++){ if(sub(g,b,0)){ b->st=2; b->y=LY; g->flying--; if(g->newx<0)g->newx=b->x; break; }
      if(g->left==0) return 1; } }
  return g->tofire==0&&g->flying==0; }
/* Zugende: -1 verloren, 1 geschafft, 0 weiter */
int endturn(G*g){
  if(g->left==0)return 1;
  w x=g->newx; if(x<0)x=g->lx; if(x<CW)x=CW; if(x>FW-CW)x=FW-CW; g->lx=x;
  g->balls+=g->extra; if(g->balls>MAXB)g->balls=MAXB;
  for(int i=0;i<g->rows*COLS;i++) if(g->used[i]){ g->used[i]=0; g->type[i]=0; }
  g->shift++;
  for(int i=0;i<g->rows*COLS;i++){ int r=i/COLS+g->shift; if(r>=11){ if(g->type[i]>=1&&g->type[i]<=6)return -1; g->type[i]=0; } }
  return 0; }
int gsize(void){ return sizeof(G); }
void setup(G*g,int rows,const unsigned char*type,const unsigned char*hp,int balls){
  memset(g,0,sizeof*g); g->rows=rows; g->balls=balls; g->lx=FW/2;
  for(int i=0;i<rows*COLS;i++){ g->type[i]=type[i]; g->hp[i]=hp[i]; if(type[i]>=1&&type[i]<=6)g->left++; }
  g->shift=rows>7?7-rows:0; }
/* Bot: probiert je Zug Winkel in Schritten von stp und nimmt den besten */
int bot(G*g0,int stp,int maxturn,int*angles){
  G g=*g0,t;
  for(int n=0;n<maxturn;n++){ long best=-1;int ba=0;
    for(int a=n%stp;a<NA;a+=stp){ t=g; shoot(&t,a); while(!step(&t)); 
      long v=0; if(t.left==0)v=1000000-t.ft; else { for(int i=0;i<g.rows*COLS;i++) if(g.type[i]>=1&&g.type[i]<=6){ int r=i/COLS+g.shift; v+=(g.hp[i]-t.hp[i])*(4+(r>6?(r-6)*3:0)); if(!t.type[i])v+=20; } v+=t.extra*40; }
      if(v>best){best=v;ba=a;} }
    shoot(&g,ba); if(angles)angles[n]=ba; while(!step(&g)); int e=endturn(&g); if(e==1)return n+1; if(e<0)return -1; }
  return -1; }

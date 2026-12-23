// Folio: a small user-space e-reader. Layout, typography, touch and rendering
// live here in Linux. The Mac displays one grayscale surface and forwards input.
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <ctype.h>
#include <unistd.h>
#define W 1264
#define H 1680
#define N 6
#define DIR "/usr/share/folio/"
#define BLACK 0
#define GREY 68
#define WHITE 255
#define LEN(a) (int)(sizeof(a)/sizeof(*(a)))
#define MID (W/2)
typedef unsigned char u8;
static u8 fb[H][W];
#ifndef FOLIO_KINDLE
static u8 wire[W*H*2];
#endif
static int clamp(int x,int a,int b){return x<a?a:x>b?b:x;}
static int min(int a,int b){return a<b?a:b;}
enum {LOGO,TITLE,H2,COVER,H3,ITALIC,SMALL,BOLD,BODY,MEDIUM,MONO,CAPS,H1,SERIF=13,SANS=18};
enum {HOUSE,BOOKS,RIBBON,SLIDERS,LEFT,RIGHT,ARROW,MOON,SAVED,SEARCH,LIST,GRID,CROSS,PLUS,MINUS,BOOK,CHECK,SORT,SUN,POWER,HELP,TYPE,BACK,OPEN,HALF,LINES,CANCEL,FULLHOME,FULLBOOKS,DOTS,DOWN,UP,CARDS,STAR};
enum {HOME,LIBRARY,MARKS,SETTINGS,READER,SLEEP,ABOUT,DESK};
enum {GO=1,READ,TURN,TOGGLE_MARK,BACKTO,SHOWFONT,SIZE,FACE,SPACE,NIGHT,MODE,FILTER,ORDER,CLEAR,UNMARK,JUMP,SCROLL,WAKE,PICK,LOCATE,MENU,ARRANGE,SHELF};
static int view=HOME,from,overlay,fontSize=2,face,air=1,dark,list,sort,active,markStart,searching;
static int currentPage=-1;
enum {TO_KINDLE=70,TO_KOREADER,TYPE_KEY};
#ifdef FOLIO_KINDLE
enum {MY_BOOKS=80, OPEN_REAL, PAGE_REAL};
static int booksRequested, booksShowing, homeCount, homeOffset, openIndex=-1;
#endif
static int leave;
static char query[30],date[48],clockText[30];
static const char *files[N]={"tide","rain","train","field","orchard","light"};
static const char *titles[N]={"The Tide Table","A House of Rain","The Night Train","Field Notes","The Last Orchard","The Light Keeper"};
static const char *wrap[N][2]={{"The Tide","Table"},{"A House","of Rain"},{"The Night","Train"},{"Field","Notes"},{"The Last","Orchard"},{"The Light","Keeper"}};
typedef struct {int adv,dx,dy,w,h;u8 *alpha;} Glyph;
static Glyph glyphs[23][101];
static u8 icons[34][112*112], art[N][881*289];
typedef struct {char text[4096];int length,anchor,started,words,pgCount;int start[128];} Story;
static Story lib[N];
typedef struct {int book,anchor;} Mark;
static Mark marks[64];
static int markCount;
static void load(void){
 FILE *f=fopen(DIR "print.bin","rb");int n,c;
 if(!f || !fread(&n,4,1,f)||!fread(&c,4,1,f)||n!=23||c!=101)exit(2);
 for(int i=0;i<n;i++)for(int j=0;j<c;j++){
  Glyph *g=&glyphs[i][j];
  if(fread(g,4,5,f)!=5)exit(3);
  int bytes=g->w*g->h;
  g->alpha=malloc(bytes);
  if(!fread(g->alpha,bytes,1,f))exit(4);
 }
 if(!fread(&n,4,1,f)||n!=LEN(icons)||fread(icons,sizeof(icons),1,f)!=1||!fread(art,sizeof(art),1,f))exit(5);
 fclose(f);
 for(int i=0;i<N;i++){
  char path[128];snprintf(path,sizeof path,DIR "library/%s.txt",files[i]);
  f=fopen(path,"r");if(!f)exit(6);
  Story *b=lib+i;b->length=fread(b->text,1,sizeof b->text-1,f);fclose(f);
  for(int j=0;j<b->length;j++){
   if(!isspace((u8)b->text[j])&&(!j||isspace((u8)b->text[j-1])))b->words++;
   if(b->text[j]=='"')b->text[j]=!j||isspace((u8)b->text[j-1])?127:128;
   if(b->text[j]==39)b->text[j]=129;
  }
 }
}
static void box(int x,int y,int w,int h,int color){
 int l=clamp(x,0,W),r=clamp(x+w,0,W);if(r<=l)return;
 for(int j=clamp(y,0,H);j<min(y+h,H);j++)memset(&fb[j][l],color,r-l);
}
static void roundbox(int x,int y,int w,int h,int radius,int color){
 box(x,y+radius,w,h-2*radius,color);
 for(int j=0,k=radius;j<radius;j++){
  while(k>0 && (radius-j)*(radius-j)+(radius-k+1)*(radius-k+1)<=radius*radius)k--;
  box(x+k,y+j,w-2*k,1,color);box(x+k,y+h-1-j,w-2*k,1,color);
 }
}
static int idx(unsigned char c){return c>=32&&c<=132?c-32:31;}
static int measure(int f,const char *s){
 int w=0;for(;*s;s++)w+=glyphs[f][idx(*s)].adv;return w;
}
static void word(int f,int x,int y,const char *s,int color,int tracking){
 for(;*s;s++){
  Glyph *g=&glyphs[f][idx(*s)];
  int l=x+g->dx,t=y+g->dy;
  for(int j=0;j<g->h;j++){
   if((unsigned)(t+j)>=H)continue;
   for(int k=0;k<g->w;k++){
    if((unsigned)(l+k)>=W)continue;
    int a=g->alpha[j*g->w+k];u8 *p=&fb[t+j][l+k];
    *p=(*p*(255-a)+color*a+127)/255;
   }
  }
  x+=g->adv+tracking;
 }
}
static void text(int f,int x,int y,const char *s){word(f,x,y,s,BLACK,0);}
static void center(int f,int x,int y,const char *s){text(f,x-measure(f,s)/2,y,s);}
static void right(int f,int x,int y,const char *s){text(f,x-measure(f,s),y,s);}
static void glyph(int id,int x,int y,int size,int ink){
 for(int j=0;j<size;j++)for(int i=0;i<size;i++){
  int l=x-size/2+i,t=y-size/2+j;if((unsigned)l>=W||(unsigned)t>=H)continue;
  int k=((j*112+56)/size)*112+(i*112+56)/size;
  int a=icons[id][k];int dx=(k%112!=111),dy=(k<112*111)*112;
  a=(a+icons[id][k+dx]+icons[id][k+dy]+icons[id][k+dx+dy])/4;
  fb[t][l]=(ink*a+fb[t][l]*(255-a)+127)/255;
 }
}
static void icon(int id,int x,int y,int size){glyph(id,x,y,size,BLACK);}
static void artbox(int b,int l,int t,int w,int h){
 int sw=min(881,w*289/h),sh=min(289,h*881/w);
 int focus[]={474,440,442,453,443,647};
 int lx=clamp(focus[b]-sw/2,0,881-sw),ty=(289-sh)/2;
 for(int y=0;y<h;y++){
  int row=(ty+(y*sh+sh/2)/h)*881;
  for(int x=0;x<w;x++){
   int src=lx+(x*sw+sw/2)/w;
   int v=art[b][row+src];
   if(sw>w)v=(v+art[b][row+min(src+1,880)])/2;
   fb[t+y][l+x]=clamp((v-12)*11/10,0,255);
  }
 }
}
typedef struct{int x,y,w,h,cmd,arg;} Target;
static Target targets[90];
static int count;
static void hit(int x,int y,int w,int h,int cmd,int arg){if(count<LEN(targets))targets[count++]=(Target){x,y,w,h,cmd,arg};}
// A word offset remains meaningful across changes of typeface or leading.
static int pageOf(int b,int pos){
 Story *s=&lib[b];int p=0;
 while(p+1<s->pgCount&&s->start[p+1]<=pos)p++;
 return p;
}
static int progress(int b){return pageOf(b,lib[b].anchor);}
static int bodyfont(void){return (face?SANS:SERIF)+fontSize;}
static int nextLine(const char *str,int off,int f,int width,char *line){
 int pos=off,space=-1,w=0;
 while(str[pos]&&str[pos]!='\n'&&pos-off<235){
  if(str[pos]==' ')space=pos;
  w+=glyphs[f][idx(str[pos])].adv;
  if(w>width){if(space>off)pos=space;break;}
  pos++;
 }
 if(pos==off&&str[pos])pos++;
 memcpy(line,str+off,pos-off);line[pos-off]=0;
 while(str[pos]==' ')pos++;
 return pos;
}
static void pages(int b,int draw){
 Story *s=lib+b;const char *str=s->text;int f=bodyfont(),p=0,i=0,y=400;
 int lead=(38+fontSize*6)*(128+air*17)/100,para=lead/2;
 char line[256];s->start[0]=0;
 while(str[i]){
  if(str[i]=='\n'){y+=para;while(str[i]=='\n')i++;continue;}
  if(y>1484){
   p++;s->start[p]=i;y=218;
  }
  int j=nextLine(str,i,f,W-196,line);
  if(draw==p)text(f,98,y,line);
  i=j;y+=lead;
 }
 s->pgCount=p+1;s->start[p+1]=s->length+1;
}
static void reflow(void){
 for(int i=0;i<N;i++)pages(i,-1);
 currentPage=progress(active);
}
static int savedOn(int b,int p){
 for(int i=0;i<markCount;i++)if(marks[i].book==b&&pageOf(b,marks[i].anchor)==p)return i;
 return -1;
}
static void describe(int b,char *out){
 Story *s=lib+b;
 if(s->started)snprintf(out,96,"Page %d of %d",progress(b)+1,s->pgCount);
 else snprintf(out,96,"%d pages",s->pgCount);
}
#include "desktop.h"
#ifdef FOLIO_KINDLE
#include "mybooks.h"
#endif
// Provide the virtual display with 16 levels of ink, encoded in byte runs.
static void flushFrame(void){
#ifdef FOLIO_KINDLE
 // KOReader consumes a full portrait BB8 directly over the local socket.
 u8 *raw=(u8 *)fb;
 for(unsigned i=0;i<sizeof fb;i++){
  int k=((raw[i]+8)/17)*17;
  raw[i]=dark?255-k:k;
 }
 if(view==HOME&&!booksShowing)printf("H %d %d %d\n",dark,homeOffset,drop);
 if(openIndex>=0){printf("O %d\n",openIndex);openIndex=-1;}
 printf("R %zu\n",sizeof fb);fwrite(fb,1,sizeof fb,stdout);fflush(stdout);
#else
 // Pack two 4-bit pixels together. XOR with the pair four pixels back
 // so the alternating desktop pattern compresses as efficiently as flat ink.
 u8 *a=(u8 *)fb;int len=sizeof fb/2,o=0,i=0;
 for(int j=0;j<len;j++){
  int k=(((a[2*j]+8)/17)<<4)|((a[2*j+1]+8)/17);
  a[j]=dark?255-k:k;
 }
 for(int j=len-1;j>=2;j--)a[j]^=a[j-2];
 while(i<len){
  int m=min(len,i+128),start=i;
  if(i+2<len&&a[i]==a[i+1]&&a[i]==a[i+2]){
   i+=3;while(i<m&&a[i]==a[start])i++;
   wire[o++]=128+i-start-1;wire[o++]=a[start];
  }else{
   i++;while(i<m&&(i+2>=len||a[i]!=a[i+1]||a[i]!=a[i+2]))i++;
   wire[o++]=i-start-1;memcpy(wire+o,a+start,i-start);o+=i-start;
  }
 }
 printf("P %d\n",o);fwrite(wire,1,o,stdout);fflush(stdout);
#endif
}
static void save(void){
 printf("S 1 %d %d %d %d %d %d %d",active,fontSize,face,air,dark,list,sort);
 for(int i=0;i<N;i++)printf(" %d",lib[i].started?lib[i].anchor:-1);
 printf(" %d",markCount);
 for(int i=0;i<markCount;i++)printf(" %d %d",marks[i].book,marks[i].anchor);
 putchar('\n');
}
static int number(char **p,int lo,int hi){return clamp((int)strtol(*p,p,10),lo,hi);}
static void restore(char *p){
 if(number(&p,0,99)!=1)return;
 active=number(&p,0,N-1);fontSize=number(&p,0,4);face=number(&p,0,1);air=number(&p,0,2);
 dark=number(&p,0,1);list=number(&p,0,1);sort=number(&p,0,1);
 for(int i=0;i<N;i++){
  int a=number(&p,-1,lib[i].length-1);lib[i].started=a>=0;lib[i].anchor=a>=0?a:0;
 }
 markCount=number(&p,0,LEN(marks));
 for(int i=0;i<markCount;i++){
  int b=number(&p,0,N-1);int pos=number(&p,0,lib[b].length-1);marks[i]=(Mark){b,pos};
 }
 reflow();
}
static void unmark(int n){
 if(n<0||n>=markCount)return;
 markCount--;memmove(marks+n,marks+n+1,(markCount-n)*sizeof(Mark));
 if(markStart>=markCount&&markStart)markStart-=5;
}
static int sleepingFrom;
static void moveTo(int pg){
 Story *s=lib+active;
 if(pg>=0&&pg<s->pgCount){s->anchor=s->start[pg];currentPage=pg;}
}
static void action(int op,int v){
 Story *s=lib+active;
 if(op!=MENU)drop=-1;
 switch(op){
#ifdef FOLIO_KINDLE
 case MY_BOOKS:action(GO,HOME);booksRequested=1;break;
 case OPEN_REAL:
  if(v>=0&&v<homeCount)openIndex=v;
  else booksRequested=1;
  break;
 case PAGE_REAL:
  if(homeCount>4){
   int pages=1+(homeCount-2)/3;
   homeOffset=3*((homeOffset/3+v+pages)%pages);
  }
  break;
#endif
 case TO_KINDLE:case TO_KOREADER:leave=op;break;
 case TYPE_KEY:{
  size_t n=strlen(query);
  if(v==8){if(n)query[n-1]=0;}
  else if(n+1<sizeof query&&measure(BODY,query)<768){query[n]=v;query[n+1]=0;}
  break;}
 case MENU:drop=drop==v?-1:v;break;
 case ARRANGE:
  action(GO,LIBRARY);
  if(v<2)list=v;
  if(v==2)sort=1;
  if(v==3)searching=1;
  break;
 case SHELF:shelf=v;break;
 case GO:
  if(v==SLEEP)sleepingFrom=view;
  if(v==ABOUT)panelFrom=view;
  view=v;overlay=0;searching=0;query[0]=0;markStart=0;break;
 case WAKE:view=sleepingFrom;break;
 case BACKTO:
  if(overlay)overlay=0;
  else if(view==READER)view=from;
  else if(searching){searching=0;query[0]=0;}
  else if(view==ABOUT)view=panelFrom;
  else if(view==HOME)view=DESK;
  else if(view==SLEEP)view=sleepingFrom;
  else view=HOME;
  break;
 case READ:from=view;active=v;lib[v].started=1;view=READER;overlay=0;break;
 case TURN:
  if(view==READER&&!overlay)moveTo(currentPage+v);
  if(view==MARKS)action(SCROLL,v*5);
#ifdef FOLIO_KINDLE
  if(view==HOME)action(PAGE_REAL,v);
#else
  if(view==HOME)shelf=(shelf+v+5)%5;
#endif
  break;
 case PICK:moveTo(v);overlay=0;break;
 case SHOWFONT:overlay=v;break;
 case TOGGLE_MARK:{
  if(view!=READER)break;
  int m=savedOn(active,progress(active));
  if(m>=0)unmark(m);
  else if(markCount<LEN(marks)){
   memmove(marks+1,marks,markCount*sizeof(Mark));marks[0]=(Mark){active,s->start[progress(active)]};markCount++;
  }
  break;}
 case UNMARK:unmark(v);break;
 case JUMP:lib[marks[v].book].anchor=marks[v].anchor;action(READ,marks[v].book);break;
 case SCROLL:if(markStart+v>=0&&markStart+v<markCount)markStart+=v;break;
 case SIZE:fontSize=clamp(v,0,4);reflow();break;
 case FACE:face=v;reflow();break;
 case SPACE:air=v;reflow();break;
 case NIGHT:dark=!dark;break;
 case MODE:list=!list;break;
 case FILTER:searching=1;query[0]=0;break;
 case CLEAR:query[0]=0;searching=0;break;
 case ORDER:sort=!sort;break;
 }
}
static void event(char *line){
 if(line[0]=='D'){
  char *end;
  time_t t=strtoll(line+2,&end,10);struct tm *tm=gmtime(&t);
#ifdef FOLIO_KINDLE
  // Keep catalog metadata in KOReader. The renderer only needs a count.
  if(*end==' '){
   homeCount=clamp(atoi(end+1),0,100000);
   if(homeOffset+1>=homeCount)homeOffset=0;
  }
#endif
  if(tm){strftime(date,sizeof date,"%a, %b %e",tm);strftime(clockText,sizeof clockText,"%I:%M %p",tm);
   if(clockText[0]=='0')memmove(clockText,clockText+1,strlen(clockText));}
  return;
 }
 if(view==SLEEP){action(WAKE,0);return;}
 if(line[0]=='T'){
  int x,y;if(sscanf(line,"T %d %d",&x,&y)!=2)return;
  for(int i=count-1;i>=0;i--){
   Target b=targets[i];
   if(x>=b.x&&x<b.x+b.w&&y>=b.y&&y<b.y+b.h){action(b.cmd,b.arg);return;}
  }
 }else if(line[0]=='C'){
  int c=atoi(line+2);size_t n=strlen(query);
  if(view==LIBRARY&&searching&&n+1<sizeof query&&measure(BODY,query)<768&&c>=32&&c<=126){query[n]=c;query[n+1]=0;}
  else if(c==32)action(TURN,1);
 }else if(line[0]=='K'){
  char *k=line+2;
  if(drop>=0&&!strcmp(k,"back")){drop=-1;return;}
  if(!strcmp(k,"next"))action(TURN,1);
  if(!strcmp(k,"prev"))action(TURN,-1);
  if(!strcmp(k,"back"))action(BACKTO,0);
  if(!strcmp(k,"home"))action(GO,HOME);
#ifdef FOLIO_KINDLE
  if(!strcmp(k,"library"))action(MY_BOOKS,0);
#else
  if(!strcmp(k,"library"))action(GO,LIBRARY);
#endif
  if(!strcmp(k,"marks"))action(GO,MARKS);
  if(!strcmp(k,"settings"))action(GO,SETTINGS);
  if(!strcmp(k,"bigger"))action(SIZE,fontSize+1);
  if(!strcmp(k,"smaller"))action(SIZE,fontSize-1);
  if(!strcmp(k,"bookmark"))action(TOGGLE_MARK,0);
  if(!strcmp(k,"delete")&&searching&&query[0])query[strlen(query)-1]=0;
  if(!strcmp(k,"enter")){
   if(view==ABOUT)action(BACKTO,0);
   else if(overlay)overlay=0;
#ifdef FOLIO_KINDLE
   else if(view==HOME)action(OPEN_REAL,0);
#else
   else if(view==HOME)action(READ,active);
#endif
   else if(view==LIBRARY&&found)action(READ,matches[0]);
   else if(view==READER)action(TURN,1);
  }
 }
}
int main(void){
 load();reflow();
 puts("FOLIO/1");fflush(stdout);char msg[1800];
 while(fgets(msg,sizeof msg,stdin)){
  msg[strcspn(msg,"\r\n")]=0;
  if(strlen(msg)<3)continue;
  if(msg[0]=='S'){restore(msg+2);continue;}
#ifdef FOLIO_KINDLE
  // The host owns the real catalog and all its touches. This transient
  // window changes neither the underlying view nor its input targets.
  if(msg[0]=='L'&&msg[1]==' '){
   booksShowing=1;
   myBooks(msg+2);
   printf("L %d\n",dark);
   flushFrame();continue;
  }
  if(booksShowing&&!strcmp(msg,"K back")){
   booksShowing=0;draw();save();flushFrame();continue;
  }
  booksShowing=0;
#endif
  event(msg);
#ifdef FOLIO_KINDLE
  if(booksRequested){
   booksRequested=0;booksShowing=1;puts("B");fflush(stdout);continue;
  }
#endif
  if(leave){save();puts(leave==TO_KINDLE?"X Kindle":"X KOReader");fflush(stdout);break;}
  draw();save();flushFrame();
 }
 return 0;
}

// Classic desktop. All coordinates are in the 1264 x 1680 guest framebuffer.
#include "chicago.h"
#include "pixels.h"
static int drop=-1,shelf=0,panelFrom=HOME;
static int macWidth(const char *s,int px){
 int w=0;for(;*s;s++)w+=(mac_width[clamp(*s,32,126)-32]+1)*px;
 return w? w-px:0;
}
static void mac(int x,int y,int px,const char *s,int color){
 for(;*s;s++){
  int c=clamp(*s,32,126)-32;
  for(int r=0;r<15;r++){
   unsigned bits=mac_bits[c][r];
   for(int col=0;bits;bits>>=1,col++)if(bits&1)box(x+col*px,y+(r-12)*px,px,px,color);
  }
  x+=(mac_width[c]+1)*px;
 }
}
static void mc(int x,int y,int px,const char *s){mac(x-macWidth(s,px)/2,y,px,s,0);}
static void dither(int x,int y,int w,int h,int sz){
 for(int j=y;j<y+h;j++)for(int i=x;i<x+w;i++)fb[j][i]=((i/sz+j/sz)&1)?0:255;
}
static void pixel(int id,int cx,int cy,int scale){
 for(int j=0;j<32;j++)for(int i=0;i<32;i++){
  char p=pixel_icons[id][j][i];int x=cx+(i-16)*scale,y=cy+(j-16)*scale;
  if(p=='o')dither(x,y,scale,scale,1);
  else if(p=='#'||p==' ')box(x,y,scale,scale,p=='#'?0:255);
 }
}
static void frame(int x,int y,int w,int h,int edge){
 box(x,y,w,h,0);box(x+edge,y+edge,w-2*edge,h-2*edge,255);
}
static void stripe(int x,int y,int w,const char *label,int closer){
 int cx=x+w/2,tw=macWidth(label,3);
 for(int i=0;i<6;i++)box(x+14,y+13+i*9,w-28,4,0);
 box(cx-tw/2-24,y+6,tw+48,60,255);mc(cx,y+55,3,label);
 if(closer){
  box(x+31,y+5,63,62,255);frame(x+39,y+12,47,47,4);
  hit(x,y-8,140,105,BACKTO,0);
 }
 box(x,y+70,w,4,0);
}
static void deskIcon(int id,int cx,int y,const char *label,int cmd,int arg,int selected){
 int w=macWidth(label,2)+32;
 pixel(id,cx,y,4);
 box(cx-w/2,y+77,w,49,selected?0:255);
 mac(cx-w/2+16,y+113,2,label,selected?255:0);
 hit(cx-150,y-96,300,241,cmd,arg);
}
static void desktop(void){
 dither(0,0,W,H,2);
 const char *labels[]={"Library","Bookmarks","Controls","Sleep"};
 for(int i=0;i<4;i++){
#ifdef FOLIO_KINDLE
  if(!i){deskIcon(0,158,1519,"My Books",MY_BOOKS,0,0);continue;}
  if(i==1){deskIcon(1,474,1519,"Story Marks",GO,MARKS,view==MARKS);continue;}
#endif
  deskIcon(i,158+316*i,1519,labels[i],GO,i==3?SLEEP:i+1,view==1+i);
 }
 if(view==DESK){
  deskIcon(4,1091,242,"Folio",GO,HOME,0);
#ifdef FOLIO_KINDLE
  deskIcon(5,1091,522,"My Books",MY_BOOKS,0,0);return;
#else
  deskIcon(5,1091,522,"Read",READ,active,0);return;
#endif
 }
#ifdef FOLIO_KINDLE
 const char *titles[]={"Folio","Sample Stories","Story Marks","Control Panel"};
#else
 const char *titles[]={"Folio","Library","Bookmarks","Control Panel"};
#endif
 box(60,131,1164,1280,0);frame(50,120,1164,1280,5);
 stripe(55,124,1154,titles[view],1);
}
static void button(int x,int y,int w,int h,const char *str,int bold,int op,int arg){
 if(bold){roundbox(x-10,y-10,w+20,h+20,29,0);roundbox(x-3,y-3,w+6,h+6,22,255);}
 roundbox(x,y,w,h,16,0);roundbox(x+4,y+4,w-8,h-8,12,255);
 int sz=macWidth(str,3)<w-25?3:2;mc(x+w/2,y+h/2+6*sz,sz,str);
 hit(x-9,y-9,w+18,h+18,op,arg);
}
static void triangle(int x,int y,int dir){
 for(int i=0;i<10;i++)box(x+dir*(i*3-14),y-19+i*2,4,40-i*4,0);
}
#ifndef FOLIO_KINDLE
static void shelfBar(void){
 int y=1330;
 box(54,y,1155,4,0);box(120,y,4,65,0);box(1140,y,4,65,0);
 triangle(86,y+34,-1);triangle(1177,y+34,1);
 dither(124,y+4,1016,60,2);
 hit(53,y-12,89,83,SHELF,(shelf+4)%5);hit(1125,y-12,85,83,SHELF,(shelf+1)%5);
 for(int i=0;i<5;i++)hit(142+i*196,y+1,196,65,SHELF,i);
 frame(124+202*shelf,y,208,69,4);
}
#endif
static void bookCover(int b,int x,int y){
 int w=320,h=370,mid=x+166;
 box(x+7,y+7,w,h,0);box(x+4,y+4,w,h,255);frame(x,y,w,h,3);box(x+14,y,2,h,0);
 artbox(b,x+16,y+3,w-19,219);box(x+15,y+221,w-15,3,0);
 center(COVER,mid,y+280,wrap[b][0]);center(COVER,mid,y+325,wrap[b][1]);
 box(mid-29,y+349,58,3,0);
 hit(x-11,y-9,w+23,h+24,READ,b);
}
#ifdef FOLIO_KINDLE
#include "home.h"
#else
static void home(void){
 int b=active;Story *s=lib+b;
 mac(91,255,2,s->started?"Continue Reading":"Featured Story",0);
 mac(1172-macWidth(date,2),255,2,date,0);
 artbox(b,88,286,1088,362);
 box(88,286,1088,2,0);box(88,646,1088,2,0);
 hit(66,205,1120,603,READ,b);
 text(measure(TITLE,titles[b])<750?TITLE:H1,87,750,titles[b]);
 char buf[120],info[96];describe(b,info);
 snprintf(buf,sizeof buf,"%s   \203   %d min read",info,(s->words+199)/200);
 word(SMALL,93,806,buf,51,0);
 button(902,695,258,96,s->started?"Resume":"Read",1,READ,b);
 box(55,847,1154,3,0);
 mac(89,911,3,"On the shelf",0);
 mc(1060,910,2,"View All");triangle(1154,898,1);hit(910,852,286,85,GO,LIBRARY);
 int ids[]={3,2,1,4,5,0},other[5],k=0;
 for(int i=0;i<N;i++)if(ids[i]!=b)other[k++]=ids[i];
 for(int i=0;i<3;i++)bookCover(other[(shelf+i)%5],88+381*i,936);
 shelfBar();
}
#endif
static int found,matches[N];
static void library(void){
 if(searching){
  frame(85,228,923,81,4);icon(SEARCH,131,270,48);
  text(BODY,178,283,query[0]?query:"Type a title");
  if(query[0])box(182+measure(BODY,query),246,3,44,0);
  button(1037,229,139,78,"Done",0,CLEAR,0);
 }else{
  mac(88,283,2,sort?"6 stories by name":"6 stories",0);
  button(508,232,195,73,"Find...",0,FILTER,0);
  button(731,232,202,73,sort?"Unsort":"Sort",0,ORDER,0);
  button(963,232,211,73,list?"Icons":"List",0,MODE,0);
 }
 box(55,335,1154,3,0);found=0;
 const int order[]={1,3,4,5,2,0};
 for(int i=0;i<N;i++){
  int b=sort?order[i]:i;
  if(!searching||strcasestr(titles[b],query))matches[found++]=b;
 }
#ifdef FOLIO_KINDLE
 if(searching){
  for(int i=0;i<found;i++){
   int b=matches[i],y=349+i*94;
   text(H3,96,y+60,titles[b]);triangle(1143,y+44,1);
   hit(72,y,1110,91,READ,b);box(89,y+90,1084,2,150);
  }
  if(!found)center(H3,MID,584,"No matching titles");
  const char *keys[]={"QWERTYUIOP","ASDFGHJKL","ZXCVBNM"};
  for(int row=0;row<3;row++){
   int n=strlen(keys[row]);
   for(int j=0;j<n;j++){
    char label[2]={keys[row][j],0};
    button(MID-55*n+j*110+7,945+row*109,96,93,label,0,TYPE_KEY,label[0]);
   }
  }
  button(263,1270,342,92,"Space",0,TYPE_KEY,32);
  button(660,1270,342,92,"Delete",0,TYPE_KEY,8);return;
 }
#endif
 if(!found){center(H2,MID,767,"No matching titles");center(BODY,MID,851,"Try a different word.");return;}
 for(int i=0;i<found;i++){
  int b=matches[i];char buf[96];describe(b,buf);
  if(list||searching){
   int y=353+i*172;
   artbox(b,90,y+17,194,126);
   text(H3,316,y+91,titles[b]);right(SMALL,1105,y+91,buf);
   triangle(1151,y+80,1);hit(58,y-4,1148,171,READ,b);if(i+1<found)box(87,y+163,1090,2,140);
  }else{
   int x=88+381*(i%3),y=383+509*(i/3);
   bookCover(b,x,y);mc(x+164,y+440,2,buf);
   hit(x,y+362,320,96,READ,b);
  }
 }
}
static void bookmarks(void){
 char buf[256];
 if(!markCount){
#ifdef FOLIO_KINDLE
  pixel(1,MID,509,7);center(H2,MID,753,"No story marks yet");
  center(BODY,MID,839,"Tap the ribbon in a sample story to save a page.");
  button(408,938,448,102,"Sample Stories",1,GO,LIBRARY);return;
#else
  pixel(1,MID,509,7);center(H2,MID,753,"Keep a page here");
  center(BODY,MID,839,"Tap the bookmark in a story to save your place.");
  button(408,938,448,102,"Open a story",1,READ,active);return;
#endif
 }
 int last=min(markStart+5,markCount);
 snprintf(buf,sizeof buf,"%d saved %s",markCount,markCount==1?"page":"pages");mac(90,267,2,buf,0);
 for(int i=markStart;i<last;i++){
  int y=318+(i-markStart)*186,b=marks[i].book,pos=marks[i].anchor;
  icon(SAVED,117,y+58,52);text(H3,179,y+68,titles[b]);
  snprintf(buf,sizeof buf,"p. %d",pageOf(b,pos)+1);right(SMALL,1043,y+65,buf);
  int end=nextLine(lib[b].text,pos,SMALL,856,buf);
  if(end<lib[b].length)strcat(buf,"\204");
  word(SMALL,179,y+127,buf,GREY,0);
  hit(74,y,1008,188,JUMP,i);icon(CROSS,1135,y+87,45);hit(1080,y,125,184,UNMARK,i);box(91,y+176,1084,2,140);
 }
 if(markCount>5){
  if(markStart>0){triangle(132,1311,-1);hit(62,1253,350,133,SCROLL,-5);}
  snprintf(buf,sizeof buf,"%d - %d   /   %d",markStart+1,last,markCount);
  mc(MID,1324,2,buf);
  if(last<markCount){triangle(1132,1311,1);hit(900,1253,306,133,SCROLL,5);}
 }
}
static void preferences(int top){
 int x=112;
 mac(x,top+65,3,"Text Size",0);
 for(int i=0;i<5;i++){
  int l=490+135*i;
  frame(l,top,119,107,4);int f=SERIF+i;
  if(i==fontSize)box(l,top,119,107,0);
  word(f,l+(119-measure(f,"A"))/2,top+68+i*2,"A",i==fontSize?255:0,0);
  hit(l,top,120,107,SIZE,i);
 }
 top+=176;
 mac(x,top+62,3,"Typeface",0);
 for(int i=0;i<2;i++){
  int l=500+i*312;
  roundbox(l,top+24,46,46,23,0);roundbox(l+4,top+28,38,38,19,255);
  if(face==i)roundbox(l+11,top+35,24,24,12,0);
  text(i?BODY:H3,l+69,top+61,i?"Sans serif":"Serif");hit(l-20,top-8,304,126,FACE,i);
 }
 top+=163;mac(x,top+64,3,"Spacing",0);
 for(int i=0;i<3;i++){
  int l=490+i*227;
  frame(l,top,205,108,4);if(i==air)box(l,top,205,108,0);
  for(int k=-1;k<=1;k++)box(l+59,top+51+k*(12+8*i),88,6,air==i?255:0);
  hit(l,top,205,106,SPACE,i);
 }
 top+=187;
 mac(x,top+53,3,"Display",0);frame(501,top+9,54,54,4);
 if(dark)for(int k=0;k<15;k++){
  box(505+3*k,top+13+k*3,5,5,0);box(547-k*3,top+13+k*3,5,5,0);
 }
 mac(582,top+54,3,"Dark Mode",0);hit(450,top-20,600,125,NIGHT,0);
}
static void settings(void){
 preferences(288);
 frame(108,1011,1048,135,3);center(bodyfont(),MID,1096,"Every morning, before the first ferry...");
 button(113,1216,406,93,"Using Folio...",0,GO,ABOUT);
 button(855,1216,295,93,"Done",1,BACKTO,0);
}
static void about(void){
 dither(0,0,W,H,2);box(76,143,1136,1420,0);frame(64,131,1136,1420,6);
 stripe(68,135,1128,"About Folio",1);
 pixel(4,218,374,6);
#ifdef FOLIO_KINDLE
 text(H1,391,355,"Folio 0.5");mac(395,421,2,"Alpine Linux   /   Paperwhite",0);
 const char *labels[]={"Open a book","Browse your library","Sample stories","Back to KOReader","Back to Kindle"};
 const char *details[]={"Tap a book on the shelf or choose My Books.","In My Books, swipe or tap Next to turn the page.","Choose File, then Sample Stories to try the reader.","Press and hold anywhere on the screen.","Close the story, then tap Exit to Kindle."};
#else
 text(H1,391,355,"Folio 0.2");mac(395,421,2,"ARM Linux   /   1264 x 1680",0);
 const char *labels[]={"Turn a page","Save your place","Change the type","Find a story","Return to the shelf"};
 const char *details[]={"Tap a page edge, swipe, or use the arrow keys.","Tap the ribbon in a story, or press Command-B.","Choose Aa to change the type size or spacing.","In Library, click Find and type a title.","Use the close box or press Escape."};
#endif
 for(int i=0;i<5;i++){
  int y=596+156*i;mac(127,y,3,labels[i],0);text(BODY,127,y+61,details[i]);
 }
 button(454,1388,356,92,"OK",1,BACKTO,0);
}
static void sleepScreen(void){
 pixel(3,MID,295,6);artbox(active,64,548,1136,524);
 center(H1,MID,1263,clockText);mc(MID,1342,2,date);
 mc(MID,1552,3,"Tap to wake");
}
static void reader(void){
 Story *s=&lib[active];int pg=progress(active);currentPage=pg;
 stripe(0,24,W,titles[active],1);
 box(968,26,275,62,255);
 mac(996,78,3,"Aa",0);hit(930,0,154,145,SHOWFONT,1);
 icon(savedOn(active,pg)<0?RIBBON:SAVED,1154,59,66);hit(1084,0,180,146,TOGGLE_MARK,0);
 if(!pg){
  center(H1,MID,275,titles[active]);box(MID-38,314,76,4,0);
 }
 pages(active,pg);
 hit(0,151,465,1350,TURN,-1);hit(465,151,334,1350,SHOWFONT,1);
 hit(799,151,465,1350,TURN,1);
 int total=s->pgCount;
 frame(55,1523,W-110,22,3);box(55,1523,(W-110)*(pg+1)/total,22,0);
 if(pg>0){triangle(99,1613,-1);hit(0,1550,347,130,TURN,-1);}
 else{mc(139,1626,2,"< Back");hit(0,1550,347,130,BACKTO,0);}
 if(pg==total-1){mc(1124,1626,2,"Done");hit(895,1550,369,130,GO,HOME);}
 else{triangle(1160,1613,1);hit(910,1550,354,130,TURN,1);}
 char buf[90];snprintf(buf,sizeof buf,"Page %d of %d...",pg+1,total);
 mc(MID,1626,2,buf);hit(346,1549,548,131,SHOWFONT,2);
 if(overlay){
  int top=overlay==1?477:1144;
  for(int y=0;y<H;y++)for(int x=0;x<W;x++)if(!((x/2+y/2)&1))fb[y][x]=255;
  count=0;hit(0,0,W,H,SHOWFONT,0);
  box(60,top+10,1164,1584-top,0);frame(50,top,1164,1584-top,5);
  hit(50,top,1164,1584-top,0,0);stripe(55,top+5,1154,overlay==1?"Reading Options":"Go to Page",1);
  if(overlay==1){
   preferences(top+182);
   button(420,1405,424,96,"OK",1,SHOWFONT,0);
  }else{
   int cell=min(159,1020/total),start=(W-total*cell)/2;
   for(int i=0;i<total;i++){
    snprintf(buf,sizeof buf,"%d",i+1);button(start+i*cell+15,1344,cell-30,104,buf,i==pg,PICK,i);
   }
  }
 }
}
typedef struct{const char *name;int op,arg;} Option;
static const Option menus[4][6]={
 {{"About Folio...",GO,ABOUT},{"Control Panel",GO,SETTINGS},{"Sleep",GO,SLEEP}},
#ifdef FOLIO_KINDLE
 {{"Home",GO,HOME},{"Open Book",OPEN_REAL,0},{"My Books",MY_BOOKS,0},
  {"Sample Stories",GO,LIBRARY},{"Story Marks",GO,MARKS},{"Close Window",BACKTO,0}},
 {{"My Books",MY_BOOKS,0},{"Control Panel",GO,SETTINGS},{"Show Desktop",GO,DESK}},
#else
 {{"Home",GO,HOME},{"Open Story",READ,-1},{"Library",GO,LIBRARY},
 {"Bookmarks",GO,MARKS},{"Close Window",BACKTO,0}},
 {{"By Icon",ARRANGE,0},{"By List",ARRANGE,1},{"By Name",ARRANGE,2},{"Find...",ARRANGE,3}},
#endif
 {{"Control Panel...",GO,SETTINGS},{"Dark Mode",NIGHT,0},{"Sleep",GO,SLEEP},{"Show Desktop",GO,DESK}
#ifdef FOLIO_KINDLE
 ,{"To KOReader",TO_KOREADER,0},{"Exit to Kindle",TO_KINDLE,0}
#endif
 }
};
static void menubar(void){
 const char *names[]={"","File","View","Special"};int left[]={12,131,289,465,687};
 box(0,0,W,84,255);box(0,80,W,4,0);
 if(drop>=0){count=0;hit(0,0,W,H,MENU,-1);}
 for(int i=0;i<4;i++){
  int x=left[i],w=left[i+1]-x;
  int selected=drop==i;
  if(selected)box(x,0,w,80,0);
  if(i==0)pixel(4,70,40,2);
  else mac(x+(w-macWidth(names[i],3))/2,58,3,names[i],selected?255:0);
  hit(x,0,w,83,MENU,i);
 }
 mac(1213-macWidth(clockText,3),58,3,clockText,0);
#ifdef FOLIO_KINDLE
 frame(708,10,265,60,3);mc(840,52,2,"Exit to Kindle");
 hit(691,0,298,88,TO_KINDLE,0);
#endif
 if(drop>=0){
  int l=left[drop],w=504,n=0;
  while(n<6&&menus[drop][n].name)n++;
  box(l+8,87,w,15+n*96,0);frame(l,80,w,15+n*96,4);
  for(int i=0;i<n;i++){
   Option opt=menus[drop][i];int y=86+i*96;
#ifdef FOLIO_KINDLE
   if(opt.op==OPEN_REAL&&homeCount<=0){mac(l+74,y+66,3,opt.name,136);continue;}
#endif
   if((opt.op==NIGHT&&dark)||(opt.op==ARRANGE&&view==LIBRARY&&((opt.arg==0&&!list)||(opt.arg==1&&list)||(opt.arg==2&&sort))))icon(CHECK,l+40,y+49,43);
   mac(l+74,y+66,3,opt.name,0);hit(l+4,y,w-8,96,opt.op,opt.arg<0?active:opt.arg);
  }
 }
}
static void draw(void){
 memset(fb,255,sizeof fb);count=0;
 if(view<=SETTINGS||view==DESK)desktop();
 switch(view){
 case HOME:home();break;case LIBRARY:library();break;case MARKS:bookmarks();break;
 case SETTINGS:settings();break;case READER:reader();break;case SLEEP:sleepScreen();break;
 case ABOUT:about();break;
 }
 if(view<=SETTINGS||view==DESK)menubar();
}

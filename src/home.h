// Kindle desktop. The host shapes real catalog metadata into the white slots.
// No title strings, paths or cover files cross into the ARM renderer.
#ifndef FOLIO_HOME_H
#define FOLIO_HOME_H

static void ornament(int x,int y,int radius,int ink){
 for(int i=-radius;i<=radius;i++){
  int d=radius-abs(i);
  box(x-d*3-1,y+3*i-1,3+6*d,3,ink);
 }
}
static void boundVolume(int index,int x){
 int y=936,w=320,h=370,cx=x+171,pattern=index%3;
 box(x+7,y+7,w,h,BLACK);box(x+4,y+4,w,h,WHITE);
 frame(x,y,w,h,4);
 // Three ornamental cloth bindings, independent of book content or format.
 box(x+4,y+4,22,h-8,BLACK);
 if(pattern==1)dither(x+4,y+4,17,h-8,2);
 if(pattern==2)box(x+7,y+4,10,h-8,WHITE);
 for(int n=0;n<2;n++){
  int b=y+39+n*(h-88);
  box(x+4,b,18,3,WHITE);box(x+4,b+6,18,3,WHITE);
 }
 box(x+31,y+4,2,h-8,BLACK);
 int cy=y+41;
 if(pattern==0){
  box(cx-120,cy-3,240,4,BLACK);
  box(cx-120,cy+6,240,2,BLACK);
  box(cx-24,cy-9,48,22,WHITE);
  ornament(cx,cy+1,5,BLACK);ornament(cx,cy+1,2,WHITE);
 }else if(pattern==1){
  box(cx-120,cy-12,240,25,BLACK);
  for(int i=-1;i<=1;i++)ornament(cx+26*i,cy,i?1:2,WHITE);
 }else{
  for(int i=-1;i<=1;i++)box(cx-110,cy+8*i,220,3,BLACK);
  box(cx-26,cy-12,52,26,WHITE);
  for(int i=-1;i<=1;i++)ornament(cx+i*15,cy+1,i?1:2,BLACK);
 }
 // Title x+44..x+297, centered at 1082. Author centered at 1202.
 box(cx-24,1161,48,3,BLACK);
 box(cx-115,1267,230,3,BLACK);
 box(cx-115,1275,230,pattern==1?7:2,BLACK);
 hit(x-12,y-8,w+26,h+19,OPEN_REAL,index);
}

static void volumeBar(void){
 int y=1330;
 box(55,y,1154,4,BLACK);
 if(homeCount<=4){
  char summary[64];
  snprintf(summary,sizeof summary,"%d %s",homeCount,homeCount==1?"book":"books");
  dither(55,y+4,1154,61,2);
  frame(MID-136,y,272,69,4);mc(MID,y+46,2,summary);return;
 }
 box(120,y,4,65,BLACK);box(1140,y,4,65,BLACK);
 triangle(86,y+34,-1);triangle(1177,y+34,1);
 dither(124,y+4,1016,60,2);
 int groups=(homeCount-2)/3+1;
 int w=clamp(1016/groups,68,508);
 int pos=(1016-w)*(homeOffset/3)/(groups-1);
 frame(120+pos,y,w+8,69,4);
 hit(55,y-11,577,80,PAGE_REAL,-1);
 hit(632,y-11,577,80,PAGE_REAL,1);
}

static void home(void){
 mac(91,255,2,"My Books",BLACK);
 mac(1172-macWidth(date,2),255,2,date,BLACK);
 if(homeCount>0){
  // The host replaces this binding when a jacket is available.
  box(95,293,336,512,BLACK);frame(88,286,336,512,4);
  box(104,290,4,504,BLACK);box(115,290,2,504,BLACK);
  box(148,333,242,4,BLACK);box(148,743,242,4,BLACK);
  pixel(5,269,540,6);
  artbox(0,474,286,702,146);
  box(474,286,702,2,BLACK);box(474,430,702,2,BLACK);
  hit(66,266,1120,562,OPEN_REAL,0);
  button(474,714,258,90,"Open",1,OPEN_REAL,0);
 }else{
  artbox(0,88,286,1088,362);
  box(88,286,1088,2,BLACK);box(88,646,1088,2,BLACK);
  text(H2,90,737,"No books found");
  text(BODY,90,801,"Check My Books for available titles.");
  button(902,695,258,96,"My Books",1,MY_BOOKS,0);
 }
 box(55,847,1154,3,BLACK);
 mac(89,911,3,"On the shelf",BLACK);
 mc(1060,910,2,"View All");triangle(1154,898,1);
 hit(910,852,286,85,MY_BOOKS,0);
 if(homeCount<=1){
  pixel(homeCount?5:0,MID,1054,5);
  center(H3,MID,1214,homeCount?"Your only book is shown above.":"Your shelf is empty.");
 }else{
  for(int i=0;i<3;i++){
   int index=homeOffset+1+i;
   if(index<homeCount)boundVolume(index,88+381*i);
  }
 }
 volumeBar();
}
#endif

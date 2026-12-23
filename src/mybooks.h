// Kindle-only library chrome. The host paints titles and authors locally.
// Do not register targets here. This sheet floats above the sample reader.
#ifndef FOLIO_MYBOOKS_H
#define FOLIO_MYBOOKS_H

static void shelfButton(int x,int y,int w,int h,const char *label,int enabled){
 int ink=enabled?BLACK:153;
 roundbox(x,y,w,h,16,ink);roundbox(x+4,y+4,w-8,h-8,12,WHITE);
 mac(x+(w-macWidth(label,3))/2,y+h/2+18,3,label,ink);
}

static void shelfDocument(char code,int y){
 // Simple three-pixel strokes keep the icons distinct at Paperwhite density.
 int x=86,t=y-36;
 if(code=='K'||code=='E'||code=='C'){
  int ink=code=='C'?85:BLACK;
  roundbox(x+3,t+3,54,72,6,ink);
  roundbox(x,t,54,72,6,ink);
  box(x+6,t+6,42,60,WHITE);
  box(x+12,t+3,3,54,ink);
  box(x,t+54,54,6,ink);
  box(x+6,t+63,42,3,WHITE);
  if(code=='K'){
   box(x+21,t+15,21,6,ink);box(x+24,t+27,15,3,ink);
   box(x+30,t+54,12,21,ink);box(x+30,t+75,3,3,ink);box(x+39,t+75,3,3,ink);
  }else if(code=='C'){
   box(x+30,t+12,6,21,ink);
   for(int i=0;i<4;i++)box(x+21+3*i,t+27+3*i,24-6*i,3,ink);
   box(x+21,t+42,24,3,ink);
  }else{
   for(int i=0;i<3;i++)box(x+21,t+15+i*9,i==2?12:21,3,ink);
  }
 }else{
  box(x+3,t+3,54,72,BLACK);frame(x,t,54,72,3);
  box(x+33,t+3,3,18,BLACK);box(x+33,t+18,21,3,BLACK);
  for(int i=0;i<6;i++){
   box(x+36+3*i,t+3*i,21-3*i,3,WHITE);
   box(x+36+3*i,t+3*i,3,3,BLACK);
  }
  for(int i=0;i<4;i++)box(x+12,t+27+9*i,i==3?18:30,3,BLACK);
 }
}

static const char *shelfKind(char code){
 switch(code){
 case 'K':return "Kindle";case 'C':return "Cloud";case 'D':return "Kindle Doc";
 case 'P':return "PDF";case 'E':return "EPUB";case 'T':return "TXT";
 default:return "File";
 }
}

static void myBooks(const char *args){
 int page=1,total=0,filter=0,search=0,warn=0;
 char codes[8]="-------",summary[80],pagination[64];
 if(sscanf(args,"%d %d %d %d %d %7s",&page,&total,&filter,&search,&warn,codes)!=6){
  total=0;warn=2;
 }
 total=clamp(total,0,9999999);
 int last=total?(total+6)/7:1;
 page=clamp(page,1,last);filter=clamp(filter,0,2);
 dither(0,0,W,H,2);
 box(0,0,W,80,WHITE);box(0,80,W,4,BLACK);
 pixel(4,70,40,2);mac(133,58,3,"Back to Folio",BLACK);
 frame(708,10,265,60,3);mc(840,52,2,"Exit to Kindle");
 mac(1213-macWidth(clockText,3),58,3,clockText,BLACK);

 box(60,131,1164,1500,BLACK);frame(50,120,1164,1500,5);
 stripe(55,124,1154,"My Books",0);
 box(86,129,63,62,WHITE);frame(94,136,47,47,4);
 const char *labels[]={"All","Kindle","My Files"};
 const int cuts[]={87,280,520,804};
 for(int i=0;i<3;i++){
  int x=cuts[i],w=cuts[i+1]-x;
  frame(x,227,w+4,82,4);
  if(filter==i)box(x,227,w+4,82,BLACK);
  mac(x+(w-macWidth(labels[i],3))/2,286,3,labels[i],filter==i?WHITE:BLACK);
 }
 shelfButton(865,227,311,82,search?"Clear":"Find...",1);
 if(total>7)snprintf(summary,sizeof summary,"%d - %d of %d titles",7*page-6,min(7*page,total),total);
 else snprintf(summary,sizeof summary,"%d %s",total,total==1?"title":"titles");
 const char *notice=warn==1?"Kindle catalog unavailable":warn?"Some titles could not be listed":"";
 // Search reserves x=90..609 at center y=370 for the host query.
 if(!search)mac(90,383,2,summary,BLACK);
 if(warn||search){
  const char *str=warn?notice:summary;
  mac(1174-macWidth(str,2),383,2,str,BLACK);
 }
 box(55,426,1154,4,BLACK);
 if(!total){
  pixel(0,MID,819,6);
  center(H2,MID,1010,search?"No matches":"No books here");
  center(BODY,MID,1081,search?"Clear the search to see your books.":
        filter?"Choose All to see the full library.":"Add books to the documents folder on your Kindle.");
 }
 for(int i=0;i<7&&7*(page-1)+i<total;i++){
  char code=codes[i];if(!code||code=='-')continue;
  // Host slots x=177..976. Title and author center at y+48 and y+105.
  int top=430+i*150;
  shelfDocument(code,top+75);
  const char *label=shelfKind(code);
  int w=macWidth(label,2)+34,x=1176-w;
  frame(x,top+48,w,54,3);mc(x+w/2,top+87,2,label);
  if(i<6&&7*(page-1)+i+1<total)box(86,top+149,1090,2,119);
 }
 box(55,1479,1154,4,BLACK);
 shelfButton(87,1504,293,85,"Previous",page>1);
 shelfButton(884,1504,292,85,"Next",page<last);
 snprintf(pagination,sizeof pagination,"Page %d of %d",page,last);
 mc(MID,1559,2,pagination);
}
#endif

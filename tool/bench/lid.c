#include "tinylid.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
// lid model.bin vad.onnx ALLCANDS list out ; list: true \t cands \t path,path,...
static unsigned char* rd(const char*p,long*sz){FILE*f=fopen(p,"rb");if(!f)return 0;fseek(f,0,SEEK_END);*sz=ftell(f);fseek(f,0,SEEK_SET);unsigned char*b=malloc(*sz);fread(b,1,*sz,f);fclose(f);return b;}
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec/1e9;}
int main(int c,char**v){long sz; unsigned char*mb=rd(v[1],&sz); TinylidModel*m=tinylid_load(mb,sz); if(!m){fprintf(stderr,"load\n");return 1;}
  unsigned char*vb=rd(v[2],&sz); tinylid_set_vad(m,vb,sz); tinylid_set_threads(m,4);
  FILE*L=fopen(v[4],"r"),*O=fopen(v[5],"w"); static char line[1<<16]; double tt=0; int k=0;
  float*pcm=malloc(sizeof(float)*16000*200);
  while(fgets(line,sizeof line,L)){ line[strcspn(line,"\n")]=0; char*tr=strtok(line,"\t"),*cand=strtok(0,"\t"),*paths=strtok(0,"\t"); if(!paths)continue;
    long n=0; char*p=strtok(paths,",");
    while(p){ unsigned char*b=rd(p,&sz); if(b){ long off=12; while(off<sz-8&&memcmp(b+off,"data",4)) off+=8+*(unsigned*)(b+off+4);
        int fl=*(unsigned short*)(b+20)==3; long bytes=*(unsigned*)(b+off+4); long cnt=bytes/(fl?4:2);
        for(long i=0;i<cnt&&n<16000*200;i++) pcm[n++]=fl?((float*)(b+off+8))[i]:((short*)(b+off+8))[i]/32768.f; free(b);} p=strtok(0,","); }
    char a[32],r[32]; float pa=0,pr=0; double t0=now();
    int ra=tinylid_detect(m,pcm,n,v[3],a,32,&pa); int rr=tinylid_detect(m,pcm,n,cand,r,32,&pr); tt+=now()-t0; k++;
    fprintf(O,"%s\t%s\t%.3f\t%s\t%.3f\t%.1f\t%d%d\n",tr,ra==1?a:"-",pa,rr==1?r:"-",pr,n/16000.0,ra,rr); fflush(O);}
  fprintf(stderr,"TIME %.1f per2calls %.3f\n",tt,tt/k); return 0;}

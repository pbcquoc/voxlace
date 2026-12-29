#include "tinylid.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
// top2 lid vad list out ; list: true \t _ \t path,path ; out: true \t speechSec \t code=p ... (top 12)
static unsigned char* rd(const char*p,long*sz){FILE*f=fopen(p,"rb");if(!f)return 0;fseek(f,0,SEEK_END);*sz=ftell(f);fseek(f,0,SEEK_SET);unsigned char*b=malloc(*sz);fread(b,1,*sz,f);fclose(f);return b;}
int main(int c,char**v){long sz;unsigned char*mb=rd(v[1],&sz);TinylidModel*m=tinylid_load(mb,sz);unsigned char*vb=rd(v[2],&sz);tinylid_set_vad(m,vb,sz);tinylid_set_threads(m,4);
 int L=tinylid_num_languages(m);float*pr=malloc(L*4);float*pcm=malloc(sizeof(float)*16000*200),*sp=malloc(sizeof(float)*16000*200);
 FILE*I=fopen(v[3],"r"),*O=fopen(v[4],"w");static char line[1<<16];
 while(fgets(line,sizeof line,I)){line[strcspn(line,"\n")]=0;char*tr=strtok(line,"\t");strtok(0,"\t");char*paths=strtok(0,"\t");if(!paths)continue;long n=0;char*p=strtok(paths,",");
  while(p){unsigned char*b=rd(p,&sz);if(b){long off=12;while(off<sz-8&&memcmp(b+off,"data",4))off+=8+*(unsigned*)(b+off+4);int fl=*(unsigned short*)(b+20)==3;long cnt=*(unsigned*)(b+off+4)/(fl?4:2);
    for(long i=0;i<cnt&&n<16000*90;i++)pcm[n++]=fl?((float*)(b+off+8))[i]:((short*)(b+off+8))[i]/32768.f;free(b);}p=strtok(0,",");}
  long k=tinylid_speech(m,pcm,n,sp); if(k<=0){fprintf(O,"%s\t0\n",tr);continue;}
  tinylid_predict_parallel(m,sp,k,16000,1,pr); fprintf(O,"%s\t%.1f",tr,k/16000.0);
  for(int t=0;t<12;t++){int bi=0;for(int i=1;i<L;i++)if(pr[i]>pr[bi])bi=i;fprintf(O,"\t%s=%.4f",tinylid_language(m,bi),pr[bi]);pr[bi]=-1;}fprintf(O,"\n");fflush(O);}
 return 0;}

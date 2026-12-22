/* putc_zimage.c - execute la VRAIE fonction putc() du zImage d origine (md5
 * eac95e7c..., putc a 0xb30) sous qemu-arm, UART0 simulee par une page de
 * memoire a 0xEC000000.  Usage : putc_zimage zImage UFCON.  GPL v2. */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <unistd.h>
#include <sys/mman.h>
static volatile unsigned *u;
static void al(int s){ (void)s; printf("  -> BOUCLE INFINIE (interrompue apres 3 s), UTXH=%08x\n", u[8]); fflush(stdout); _exit(3); }
int main(int c,char**v){
  static unsigned char f[2<<20]; FILE*fp=fopen(v[1],"rb"); size_t n=fread(f,1,sizeof f,fp);
  unsigned char*b=mmap(0,4<<20,7,MAP_PRIVATE|MAP_ANONYMOUS,-1,0); memcpy(b,f,n);
  u=mmap((void*)0xec000000,4096,3,MAP_PRIVATE|MAP_ANONYMOUS|MAP_FIXED,-1,0);
  if(b==MAP_FAILED||u==MAP_FAILED){perror("mmap");return 1;}
  unsigned got=0xb54+*(unsigned*)(b+0xb9c);
  unsigned*g1=(unsigned*)(b+got+*(unsigned*)(b+0xba0)),*g2=(unsigned*)(b+got+*(unsigned*)(b+0xba4));
  printf("GOT@%x fifo_mask@%x fifo_max@%x (zImage %x octets)\n",got,*g1,*g2,(unsigned)n);
  *g1+=(unsigned)b;*g2+=(unsigned)b; /* relocation faite par head.S ; bss = 0 */
  if((unsigned char*)*g1<b+n) *(unsigned*)*g1=0; if((unsigned char*)*g2<b+n) *(unsigned*)*g2=0;
  u[2]=strtoul(v[2],0,0); u[4]=6; u[6]=0; u[8]=0;
  printf("UFCON=%x UTRSTAT=6 UFSTAT=0 : putc('U')\n",u[2]); fflush(stdout);
  __builtin___clear_cache((char*)b,(char*)b+n);
  signal(SIGALRM,al); alarm(3); ((void(*)(int))(b+0xb30))('U');
  printf("  -> revient, UTXH=%02x\n",u[8]); return 0;}

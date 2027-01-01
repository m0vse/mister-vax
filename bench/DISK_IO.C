/* OpenVMS VAX, Compaq C. Synchronous, one request at a time.
 * Creates a new file version in the current directory. Never writes a device.
 * For scratch tests use a directory on the disk under test.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <rms.h>
#include <starlet.h>
#include <descrip.h>
#include <iodef.h>

#define BLOCK 512
#define CHUNK 32
#define BLOCKS 4096
#define COUNT 256
static unsigned int buf[CHUNK*BLOCK/4], expected[CHUNK*BLOCK/4];
static struct FAB fab;
static struct RAB rab;
static char path[64];
static unsigned short chan;
static unsigned int start[2];
static unsigned int seed;
static unsigned char changed[BLOCKS];

static void check(unsigned int s)
{
    if (!(s & 1)) {
        printf("Failure %08X, FAB %08X RAB %08X, VBN %u\n",
               s, fab.fab$l_sts, rab.rab$l_sts, rab.rab$l_bkt);
        exit(s);
    }
}

static void begin(void)
{
    seed = 73;
    check(sys$gettim(start));
}

static void report(char *name, int count, int blocks)
{
    unsigned int now[2];
    double sec;
    check(sys$gettim(now));
    sec = ((double)(now[1]-start[1])*4294967296.0 +
           (double)now[0] - (double)start[0]) / 10000000.0;
    if (sec <= 0) exit(2);
    printf("%s %d x %d B  %.3f s  %.0f kB/s  %.1f IO/s  %.2f ms\n",
           name,count,blocks*BLOCK,sec,(double)count*blocks*BLOCK/sec/1000,
           count/sec,sec*1000/count);
    fflush(stdout);
}

static unsigned int random_block(unsigned int range)
{
    seed=seed*1664525u+1013904223u;
    return (seed>>8)%range;
}

static void raw(int random, int blocks, int count)
{
    unsigned short iosb[4];
    int i;
    begin();
    for (i=0;i<count;i++) {
        unsigned int lbn=random ? random_block(131072) : 4096+i*blocks;
        check(sys$qiow(0,chan,IO$_READLBLK,iosb,0,0,buf,blocks*BLOCK,lbn,0,0,0));
        check(iosb[0]);
        if (iosb[1]!=blocks*BLOCK) exit(2);
    }
    report(random ? "Disk rnd R" : "Disk seq R",count,blocks);
}

static void file_open(int create)
{
    fab=cc$rms_fab;
    fab.fab$l_fna=path;
    fab.fab$b_fns=strlen(path);
    fab.fab$b_fac=FAB$M_BIO|FAB$M_GET|FAB$M_PUT;
    if (create) {
        fab.fab$l_alq=BLOCKS;
        fab.fab$l_fop=FAB$M_CBT;
        fab.fab$b_rfm=FAB$C_FIX;
        fab.fab$w_mrs=BLOCK;
        check(sys$create(&fab));
    } else check(sys$open(&fab));
    rab=cc$rms_rab;
    rab.rab$l_fab=&fab;
    rab.rab$l_ubf=(char*)buf;
    rab.rab$l_rbf=(char*)buf;
    check(sys$connect(&rab));
}

static void pattern(unsigned int *p, int block, int rewrite)
{
    int j;
    unsigned int v=0x6b39e75du ^ (block*0x1020305u);
    if (rewrite) v=~v;
    for (j=0;j<BLOCK/4;j++) p[j]=v+j;
}

static void transfer(int write, int block, int n)
{
    rab.rab$l_bkt=block+1;
    if (write) {
        rab.rab$w_rsz=n*BLOCK;
        check(sys$write(&rab));
    } else {
        rab.rab$w_usz=n*BLOCK;
        check(sys$read(&rab));
        if (rab.rab$w_rsz!=n*BLOCK) exit(2);
    }
}

static void verify(void)
{
    int i,j;
    check(sys$close(&fab));
    file_open(0);
    for (i=0;i<BLOCKS;i+=CHUNK) {
        transfer(0,i,CHUNK);
        for (j=0;j<CHUNK;j++)
            pattern(expected+j*(BLOCK/4),i+j,changed[i+j]);
        if (memcmp(buf,expected,sizeof(buf))) {
            printf("Mismatch at chunk starting VBN %d\n",i+1);
            exit(2);
        }
    }
    puts("Verified 2097152 bytes after reopen");
}

int main(void)
{
    int i,j,k;
    unsigned int stamp[2];
    $DESCRIPTOR(dev,"DKA100:");
    check(sys$gettim(stamp));
    sprintf(path,"DIO_%08X_%08X.TMP",stamp[1],stamp[0]);
    printf("Scratch %s\n",path);
    check(sys$assign(&dev,&chan,0,0));
    raw(0,CHUNK,BLOCKS/CHUNK);
    raw(0,CHUNK,BLOCKS/CHUNK);
    raw(0,8,BLOCKS/8);
    raw(1,1,COUNT);
    check(sys$dassgn(chan));
    file_open(1);
    begin();
    for (i=0;i<BLOCKS;i+=CHUNK) {
        for (j=0;j<CHUNK;j++) pattern(buf+j*(BLOCK/4),i+j,0);
        transfer(1,i,CHUNK);
    }
    check(sys$flush(&rab));
    report("File new W",BLOCKS/CHUNK,CHUNK);
    verify();
    begin();
    for (i=0;i<BLOCKS;i+=CHUNK) {
        for (j=0;j<CHUNK;j++) {
            changed[i+j]=1;
            pattern(buf+j*(BLOCK/4),i+j,1);
        }
        transfer(1,i,CHUNK);
    }
    check(sys$flush(&rab));
    report("File seq W",BLOCKS/CHUNK,CHUNK);
    verify();
    begin();
    for (i=0;i<BLOCKS;i+=CHUNK) transfer(0,i,CHUNK);
    report("File seq R",BLOCKS/CHUNK,CHUNK);
    begin();
    for (i=0;i<COUNT;i++) transfer(0,random_block(BLOCKS),1);
    report("File rnd R",COUNT,1);
    begin();
    for (i=0;i<COUNT;i++) {
        k=random_block(BLOCKS);
        changed[k]=0;
        pattern(buf,k,0);
        transfer(1,k,1);
    }
    check(sys$flush(&rab));
    report("File rnd W",COUNT,1);
    verify();
    check(sys$close(&fab));
    puts("PASS");
    return 0;
}

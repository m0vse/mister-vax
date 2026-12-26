// Linux companion to deuna_mailbox.sv. The TAP is private, nonpersistent
// and initially down. Never reconfigure the host's physical interface.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <arpa/inet.h>
#include <linux/if_packet.h>
#include <linux/if_ether.h>
#include <linux/if.h>
#include <linux/if_tun.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

enum { TX=0, RX=2, HEART=4, ID=6, SEQ=8, SAMPLE=10, IO_SAMPLE=12, TX_DATA=16, RX_DATA=1024 };
static volatile sig_atomic_t quit;
static void stop(int sig) { (void)sig; quit=1; }
static uint32_t crc32(const uint8_t *data, size_t n) {
    uint32_t crc=~0u;
    while(n--) {
        crc^=*data++;
        for(int bit=0;bit<8;bit++) crc=(crc>>1)^((crc&1)?0xedb88320u:0);
    }
    return ~crc;
}
static uint64_t now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC,&t);
    return (uint64_t)t.tv_sec*1000+t.tv_nsec/1000000;
}
static int signature(volatile uint32_t *m) {
    return m[ID]==0x304e0101 && m[ID+1]==0x4b413735;
}
// Only aligned word accesses to the uncached DDR mapping. Length publishes
// a complete frame, with the matching barrier on the consumer side.
static void publish(volatile uint32_t *m, uint8_t *buf, size_t n) {
    while(n<60) buf[n++]=0;
    uint32_t crc=crc32(buf,n);
    for(int i=0;i<4;i++) buf[n++]=crc>>(8*i);
    for(size_t i=0;i<n;i+=4) {
        uint32_t w=0;
        for(size_t j=0;j<4 && i+j<n;j++) w|=(uint32_t)buf[i+j]<<(8*j);
        m[RX_DATA+i/4]=w;
    }
    __sync_synchronize();
    m[RX]=(uint32_t)n;
}
static int consume(volatile uint32_t *m, uint8_t *buf) {
    uint32_t n=m[TX];
    if(!n) return 0;
    __sync_synchronize();
    if(n<64 || n>1518) return -1;
    for(uint32_t i=0;i<n;i+=4) {
        uint32_t w=m[TX_DATA+i/4];
        for(uint32_t j=0;j<4 && i+j<n;j++) buf[i+j]=w>>(8*j);
    }
    return crc32(buf,n)==0x2144df1c ? (int)n-4 : -1;
}
static int selftest(void) {
    uint32_t mock[2048]={0};
    uint8_t a[1520]={0},b[1520];
    if(crc32((const uint8_t *)"123456789",9)!=0xcbf43926) return 1;
    for(int n=14;n<=1514;n++) {
        for(int i=0;i<n;i++) a[i]=(uint8_t)(i*113);
        publish(mock,a,n);
        mock[TX]=mock[RX];
        memcpy(mock+TX_DATA,mock+RX_DATA,1520);
        if(consume(mock,b)!=(n<60?60:n) || memcmp(a,b,n)) return 1;
        mock[TX_DATA]^=1;
        if(consume(mock,b)!=-1) return 1;
    }
    puts("PASS TAP Ethernet padding, FCS and bounds");
    return 0;
}
// The launcher creates this macvlan inside a dedicated namespace.
// Bind only to the guest interface, with no promiscuous capture.
static int guest_socket(void) {
    int fd=socket(AF_PACKET,SOCK_RAW|SOCK_NONBLOCK|SOCK_CLOEXEC,0);
    if(fd<0) return -1;
    struct ifreq ifr={.ifr_name="vaxlan0"};
    if(ioctl(fd,SIOCGIFINDEX,&ifr)<0) goto fail;
    struct sockaddr_ll addr={.sll_family=AF_PACKET,.sll_protocol=htons(ETH_P_ALL),
                             .sll_ifindex=ifr.ifr_ifindex};
    if(bind(fd,(struct sockaddr *)&addr,sizeof addr)<0) goto fail;
    // DEUNA mode and the guest multicast list control admission.
    struct packet_mreq mr={.mr_ifindex=addr.sll_ifindex,.mr_type=PACKET_MR_ALLMULTI};
    if(setsockopt(fd,SOL_PACKET,PACKET_ADD_MEMBERSHIP,&mr,sizeof mr)<0) goto fail;
    return fd;
fail:
    close(fd);
    return -1;
}
static int tap_socket(void) {
    int fd=open("/dev/net/tun",O_RDWR|O_NONBLOCK|O_CLOEXEC);
    if(fd<0) return -1;
    struct ifreq ifr={.ifr_name="vax750",.ifr_flags=IFF_TAP|IFF_NO_PI|IFF_TUN_EXCL};
    if(ioctl(fd,TUNSETIFF,&ifr)<0) { close(fd); return -1; }
    return fd;
}
// No heartbeat writes or UART access. These counters wrap at 65536.
static int show_cpu(volatile uint32_t *m) {
    for(int i=0;i<5;i++) {
        uint32_t hi=0,pc=0,counts=0;
        int retry=10;
        do {
            hi=m[SAMPLE+1]; pc=m[SAMPLE]; counts=m[SEQ+1];
            if(hi==m[SAMPLE+1]) break;
        } while(--retry);
        if(!retry || !signature(m) || hi>>24!=0x75) {
            fprintf(stderr,"CPU snapshot unavailable in this core\n");
            return 1;
        }
        printf("PC=%08X IR=%02X uPC=%04X dispatch=%04X commit=%04X reset=%u fault=%u\n",
               pc,hi&255,(hi>>8)&0x3fff,counts>>16,counts&65535,(hi>>23)&1,(hi>>22)&1);
        uint32_t io=m[IO_SAMPLE+1],csr=m[IO_SAMPLE];
        if((io>>24)==0xde && io==m[IO_SAMPLE+1])
            printf("IPL=%02X PCSR0=%04X PCSR1=%04X fn=%03o irq=%u state=%u ring=%u suspended=%u\n",
                   (io>>19)&31,csr&65535,csr>>16,(io>>8)&255,(io>>3)&1,io&7,(io>>7)&1,(io>>6)&1);
        if(i!=4) usleep(100000);
    }
    return 0;
}
int main(int argc,char **argv) {
    if(argc==2 && !strcmp(argv[1],"--selftest")) return selftest();
    int lan=argc==2 && !strcmp(argv[1],"--macvlan");
    int cpu=argc==2 && !strcmp(argv[1],"--cpu");
    if(argc!=1 && !lan && !cpu) { fprintf(stderr,"Usage: ka750-tap [--selftest|--macvlan|--cpu]\n"); return 2; }
#ifdef KA750_TAP_TEST
    // Test builds have no access path to physical DDR.
    int mem=STDIN_FILENO;
    const off_t offset=0;
#else
    int mem=open("/dev/mem",(cpu?O_RDONLY:O_RDWR)|O_SYNC|O_CLOEXEC);
    const off_t offset=0x30ffe000;
#endif
    if(mem<0) { perror("/dev/mem"); return 1; }
    volatile uint32_t *m=mmap(NULL,8192,PROT_READ|(cpu?0:PROT_WRITE),MAP_SHARED,mem,offset);
    close(mem);
    if(m==MAP_FAILED) { perror("mailbox"); return 1; }
    uint32_t seq=m[SEQ];
    usleep(50000);
    if(!signature(m) || m[SEQ]==seq) {
        fprintf(stderr,"No live VAX750 Ethernet mailbox\n"); return 1;
    }
    if(cpu) return show_cpu(m);
    int fd=lan ? guest_socket() : tap_socket();
    if(fd<0) { perror(lan ? "vaxlan0" : "TAP"); return 1; }
    signal(SIGTERM,stop); signal(SIGINT,stop); signal(SIGHUP,stop);
    fprintf(stderr,"%s\n",lan ? "DEUNA attached to vaxlan0" :
            "TAP vax750 created, waiting for link configuration");
    uint8_t buf[2048];
    uint64_t last=now_ms(),beat=0;
    int rc=0;
    while(!quit) {
        uint64_t now=now_ms();
        if(!signature(m)) return 1;
        if(seq!=m[SEQ]) { last=now; seq=m[SEQ]; }
        if(now-last>500) { fprintf(stderr,"Mailbox inactive\n"); return 1; }
        if(now-beat>=100) { m[HEART]=(uint32_t)now|1; beat=now; }
        int n=consume(m,buf);
        if(n) {
            int sent=n<0 ? 0 : (int)write(fd,buf,n);
            if(sent>=0 || errno==EIO || errno==ENETDOWN) {
                __sync_synchronize(); m[TX]=0;
            } else if(errno!=EAGAIN && errno!=EINTR) { perror("Ethernet write"); rc=1; break; }
        }
        struct pollfd p={.fd=fd,.events=m[RX]?0:POLLIN};
        if(poll(&p,1,1)<0) {
            if(errno==EINTR) continue;
            perror("poll"); rc=1; break;
        }
        if(p.revents&(POLLERR|POLLHUP|POLLNVAL)) { rc=1; break; }
        if(p.revents&POLLIN) {
            ssize_t got=read(fd,buf,sizeof buf);
            if(got>=14 && got<=1514) publish(m,buf,(size_t)got);
            else if(got<0 && errno!=EAGAIN && errno!=EINTR) { perror("Ethernet read"); rc=1; break; }
        }
    }
    if(signature(m)) m[HEART]=0;
    close(fd);
    return rc;
}

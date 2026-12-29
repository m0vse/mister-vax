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
#include <linux/virtio_net.h>
#include <sys/uio.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#ifdef KA42_TAP
#define BOARD_ID 0x4b413432
#define CPU_ID 0x42
#define MAILBOX_ADDR 0x311fe000
#define CORE_NAME "VAXstation"
#define TAP_NAME "vax3100"
#else
#define BOARD_ID 0x4b413735
#define CPU_ID 0x75
#define MAILBOX_ADDR 0x30ffe000
#define CORE_NAME "VAX750"
#define TAP_NAME "vax750"
#endif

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
    return m[ID]==0x304e0101 && m[ID+1]==BOARD_ID;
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
// AF_PACKET sees Linux GRO aggregates on macvlan. PACKET_VNET_HDR
// supplies the actual MSS even when two small segments fit in one MTU.
// Keep one aggregate until all of its frames have crossed the mailbox.
struct ingress {
    struct virtio_net_hdr hdr;
    uint8_t packet[14+65535];
    size_t size, offset;
};
static uint16_t be16(const uint8_t *p) { return (p[0]<<8)|p[1]; }
static void put16(uint8_t *p, uint16_t x) { p[0]=x>>8; p[1]=x; }
static uint16_t checksum(const uint8_t *p,size_t n,uint32_t sum) {
    while(n>=2) { sum+=be16(p); p+=2; n-=2; }
    if(n) sum+=*p<<8;
    while(sum>>16) sum=(sum&65535)+(sum>>16);
    return (uint16_t)~sum;
}
// Return one wire frame without FCS. Reject unsupported offloads rather
// than forwarding truncated data or treating ordinary bad checksums as good.
static size_t next_frame(struct ingress *r,uint8_t *out) {
    size_t n=r->size;
    r->size=0;
    if(n<14 || n>sizeof r->packet) return 0;
    if(r->hdr.gso_type==VIRTIO_NET_HDR_GSO_NONE) {
        if(n>1514) return 0;
        memcpy(out,r->packet,n);
        if(r->hdr.flags & VIRTIO_NET_HDR_F_NEEDS_CSUM) {
            size_t start=r->hdr.csum_start, field=start+r->hdr.csum_offset;
            if(start<14 || field+2>n) return 0;
            put16(out+field,checksum(out+start,n-start,0));
        }
        return n;
    }
    size_t mss=r->hdr.gso_size, off=r->offset;
    const uint8_t *ip=r->packet+14;
    if((r->hdr.gso_type & ~VIRTIO_NET_HDR_GSO_ECN)!=VIRTIO_NET_HDR_GSO_TCPV4 ||
       !mss || n<54 || be16(r->packet+12)!=ETH_P_IP || ip[0]>>4!=4 ||
       ip[9]!=6 || (be16(ip+6)&0x3fff) || be16(ip+2)!=n-14) return 0;
    size_t ihl=(ip[0]&15)*4;
    if(ihl<20 || 14+ihl+20>n) return 0;
    const uint8_t *tcp=ip+ihl;
    size_t thl=(tcp[12]>>4)*4, head=14+ihl+thl;
    if(thl<20 || head+off>=n || head+mss>1514 || (tcp[13]&0x26)) return 0;
    size_t len=n-head-off;
    if(len>mss) len=mss;
    memcpy(out,r->packet,head);
    memcpy(out+head,r->packet+head+off,len);
    uint8_t *v4=out+14,*t=v4+ihl;
    put16(v4+2,ihl+thl+len);
    put16(v4+4,be16(ip+4)+off/mss);
    put16(v4+10,0);
    put16(v4+10,checksum(v4,ihl,0));
    uint32_t seq=((uint32_t)be16(tcp+4)<<16)|be16(tcp+6);
    seq+=off;
    put16(t+4,seq>>16); put16(t+6,seq);
    if(off) t[13]&=~0x80; // CWR on the first segment only
    if(head+off+len<n) {
        t[13]&=~0x09; // PSH and FIN on the last segment only
        r->offset+=len;
        r->size=n;
    }
    uint32_t pseudo=6+thl+len;
    for(int i=12;i<20;i+=2) pseudo+=be16(v4+i);
    put16(t+16,0);
    put16(t+16,checksum(t,thl+len,pseudo));
    return head+len;
}
static ssize_t send_frame(int fd,int lan,uint8_t *data,size_t n) {
    if(!lan) return write(fd,data,n);
    struct virtio_net_hdr hdr={0};
    struct iovec parts[]={{&hdr,sizeof hdr},{data,n}};
    return writev(fd,parts,2);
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
    // A GRO skb can retain several pages per original segment. Leave
    // room for a full TCP window while the FPGA drains one frame at a time.
    int rcvbuf=1024*1024;
    if(setsockopt(fd,SOL_SOCKET,SO_RCVBUF,&rcvbuf,sizeof rcvbuf)<0) goto fail;
    int vnet=1;
    if(setsockopt(fd,SOL_PACKET,PACKET_VNET_HDR,&vnet,sizeof vnet)<0) goto fail;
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
    struct ifreq ifr={.ifr_name=TAP_NAME,.ifr_flags=IFF_TAP|IFF_NO_PI|IFF_TUN_EXCL};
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
        if(!retry || !signature(m) || hi>>24!=CPU_ID) {
            fprintf(stderr,"CPU snapshot unavailable in this core\n");
            return 1;
        }
#ifdef KA42_TAP
        printf("PC=%08X advance=%04X reset=%u fault=%u LBA=%u\n",
               pc,counts&65535,(hi>>23)&1,(hi>>22)&1,m[IO_SAMPLE]);
#else
        printf("PC=%08X IR=%02X uPC=%04X dispatch=%04X commit=%04X reset=%u fault=%u\n",
               pc,hi&255,(hi>>8)&0x3fff,counts>>16,counts&65535,(hi>>23)&1,(hi>>22)&1);
        uint32_t io=m[IO_SAMPLE+1],csr=m[IO_SAMPLE];
        if((io>>24)==0xde && io==m[IO_SAMPLE+1])
            printf("IPL=%02X PCSR0=%04X PCSR1=%04X fn=%03o irq=%u state=%u ring=%u suspended=%u\n",
                   (io>>19)&31,csr&65535,csr>>16,(io>>8)&255,(io>>3)&1,io&7,(io>>7)&1,(io>>6)&1);
#endif
        if(i!=4) usleep(100000);
    }
    return 0;
}
int main(int argc,char **argv) {
    if(argc==2 && !strcmp(argv[1],"--selftest")) return selftest();
    int lan=argc==2 && !strcmp(argv[1],"--macvlan");
    int cpu=argc==2 && !strcmp(argv[1],"--cpu");
#ifdef KA42_TAP
    if(lan) { fprintf(stderr,"Use the isolated TAP for KA42\n"); return 2; }
#endif
    if(argc!=1 && !lan && !cpu) { fprintf(stderr,"Usage: ka750-tap [--selftest|--macvlan|--cpu]\n"); return 2; }
#ifdef KA750_TAP_TEST
    // Test builds have no access path to physical DDR.
    int mem=STDIN_FILENO;
    const off_t offset=0;
#else
    int mem=open("/dev/mem",(cpu?O_RDONLY:O_RDWR)|O_SYNC|O_CLOEXEC);
    const off_t offset=MAILBOX_ADDR;
#endif
    if(mem<0) { perror("/dev/mem"); return 1; }
    volatile uint32_t *m=mmap(NULL,8192,PROT_READ|(cpu?0:PROT_WRITE),MAP_SHARED,mem,offset);
    close(mem);
    if(m==MAP_FAILED) { perror("mailbox"); return 1; }
    uint32_t seq=m[SEQ];
    usleep(50000);
    if(!signature(m) || m[SEQ]==seq) {
        fprintf(stderr,"No live " CORE_NAME " Ethernet mailbox\n"); return 1;
    }
    if(cpu) return show_cpu(m);
    int fd=lan ? guest_socket() : tap_socket();
    if(fd<0) { perror(lan ? "vaxlan0" : "TAP"); return 1; }
    signal(SIGTERM,stop); signal(SIGINT,stop); signal(SIGHUP,stop);
    fprintf(stderr,"%s\n",lan ? "DEUNA attached to vaxlan0" :
            "TAP " TAP_NAME " created, waiting for link configuration");
    static struct ingress rx;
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
            int sent=n<0 ? 0 : (int)send_frame(fd,lan,buf,n);
            if(sent>=0 || errno==EIO || errno==ENETDOWN) {
                __sync_synchronize(); m[TX]=0;
            } else if(errno!=EAGAIN && errno!=EINTR) { perror("Ethernet write"); rc=1; break; }
        }
        if(rx.size && !m[RX]) {
            size_t len=next_frame(&rx,buf);
            if(len) publish(m,buf,len);
            continue;
        }
        struct pollfd p={.fd=fd,.events=m[RX]?0:POLLIN};
        if(poll(&p,1,1)<0) {
            if(errno==EINTR) continue;
            perror("poll"); rc=1; break;
        }
        if(p.revents&(POLLERR|POLLHUP|POLLNVAL)) { rc=1; break; }
        if(p.revents&POLLIN) {
            struct iovec parts[]={{&rx.hdr,sizeof rx.hdr},{rx.packet,sizeof rx.packet}};
            ssize_t got=lan ? readv(fd,parts,2) : read(fd,rx.packet,sizeof rx.packet);
            if(got<0) {
                if(errno==EAGAIN || errno==EINTR) continue;
                perror("Ethernet read"); rc=1; break;
            }
            size_t prefix=lan ? sizeof rx.hdr : 0;
            if((size_t)got>prefix) { rx.size=(size_t)got-prefix; rx.offset=0; }
        }
    }
    if(signature(m)) m[HEART]=0;
    close(fd);
    return rc;
}

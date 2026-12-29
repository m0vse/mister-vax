// Exercise the same decoder as the ARM helper without a packet socket or /dev/mem.
#define KA750_TAP_TEST
#define main tap_main
#include "../mister/ka750-tap.c"
#undef main
#include <assert.h>

static void burst(unsigned mss,unsigned payload,unsigned options) {
    struct ingress r={0};
    unsigned head=54+options;
    r.hdr.gso_type=VIRTIO_NET_HDR_GSO_TCPV4;
    r.hdr.gso_size=mss;
    r.hdr.flags=VIRTIO_NET_HDR_F_NEEDS_CSUM;
    r.hdr.csum_start=34;
    r.hdr.csum_offset=16;
    r.size=head+payload;
    put16(r.packet+12,ETH_P_IP);
    uint8_t *ip=r.packet+14,*tcp=ip+20;
    ip[0]=0x45;
    ip[9]=6;
    ip[12]=10; ip[15]=1; ip[16]=10; ip[19]=2;
    put16(ip+2,r.size-14);
    put16(ip+4,65534);
    put16(tcp+4,65535);
    put16(tcp+6,65530);
    tcp[12]=((20+options)/4)<<4;
    tcp[13]=0x99; // CWR, ACK, PSH, FIN
    memset(tcp+20,1,options);
    for(unsigned i=0;i<payload;i++) r.packet[head+i]=i%251;
    uint8_t out[1514];
    for(unsigned off=0;off<payload;off+=mss) {
        unsigned len=payload-off<mss ? payload-off : mss;
        assert(next_frame(&r,out)==head+len);
        assert(be16(out+16)==head+len-14);
        assert(be16(out+18)==(uint16_t)(65534+off/mss));
        assert(checksum(out+14,20,0)==0);
        assert(checksum(out+34,20+options+len,0x1403+6+20+options+len)==0);
        assert((((uint32_t)be16(out+38)<<16)|be16(out+40))==off-6u);
        assert(out[47]==(0x10|(off ? 0 : 0x80)|(off+len==payload ? 9 : 0)));
        assert(!memcmp(out+54,tcp+20,options));
        assert(!memcmp(out+head,r.packet+head+off,len));
        assert(!!r.size==(off+len<payload));
    }
}
int main(void) {
    burst(512,1024,0); // Coalesced packet smaller than the MTU
    burst(1024,29696,0);
    burst(1460,64001,0);
    burst(1448,16385,12);
    uint8_t out[1514];
    struct ingress r={0};
    r.size=1515;
    assert(!next_frame(&r,out));
    r.size=1514;
    assert(next_frame(&r,out)==1514);
    r.size=1078;
    r.hdr.flags=VIRTIO_NET_HDR_F_NEEDS_CSUM;
    r.hdr.csum_start=34;
    r.hdr.csum_offset=16;
    put16(r.packet+50,0x1234);
    assert(next_frame(&r,out)==1078 && be16(out+50)==0xedcb);
    r.size=60;
    r.hdr.csum_offset=65535;
    assert(!next_frame(&r,out));
    r.size=60;
    r.hdr.gso_type=VIRTIO_NET_HDR_GSO_TCPV4;
    assert(!next_frame(&r,out));
    puts("PASS DEUNA Linux GRO segmentation, lengths, flags, sequence wrap and checksums");
}

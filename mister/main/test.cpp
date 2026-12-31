// No hardware or Linux network interface required.
#include <cassert>
#include <cstdint>
#include <cstring>
#include <cstdio>
#define VAX_ENET_TEST
static uint32_t ram[2048], mapped, gate, port;
static char core[32];
static bool opened, incoming, sent;
static int closes;
static uint8_t packet[1520];
static uint32_t user_io_status_get(const char *name) { return !strcmp(name,"[2]") ? gate : port; }
static char *user_io_get_core_name(int) { return core; }
static void *shmem_map(uint32_t address, uint32_t size) { assert(size==8192); mapped=address; return ram; }
static int shmem_unmap(void *p, uint32_t) { assert(p==ram); mapped=0; return 0; }
static bool macvlan, fail_private;
static int private_calls;
static bool use_private_macvlan() {
    assert(macvlan && !opened);
    ++private_calls;
    return !fail_private;
}
#include "vax_enet.cpp"
static const char *expected="tap0";
static bool offloads_disabled, fail_create, fail_filter;
static int filtered;
static const uint8_t station[]={2,0,0,0,0x42,1};
int ethernet_open(const char *name, int promiscuous) {
    assert(!opened && !strcmp(name,expected));
    assert(promiscuous==(!strcmp(name,"eth0") || !strcmp(name,"eth1")));
    assert(macvlan==!strcmp(name,"vaxnet0"));
    opened=true;
    return 1;
}
void ethernet_close() { assert(opened); ++closes; opened=false; }
void ethernet_send(const uint8_t *data, int len) { assert(len==60 && !memcmp(data,packet,60)); sent=true; }
int ethernet_recv_nb(uint8_t *data, int) {
	if (!incoming) return 0;
	incoming=false;
	memcpy(data,packet,43);
	return 43;
}
int ethernet_macvlan_create(const char *parent, const char *name, const uint8_t *address) {
    assert(!macvlan && !strcmp(parent,"eth0") && !strcmp(name,"vaxnet0"));
    assert(!memcmp(address,station,6));
    macvlan=!fail_create;
    return macvlan;
}
void ethernet_macvlan_delete(const char *name) {
    assert(macvlan && !opened && !strcmp(name,"vaxnet0"));
    macvlan=false;
}
int ethernet_set_mac_filter_mcast(const uint8_t *address) {
    assert(opened && offloads_disabled && !memcmp(address,station,6));
    ++filtered;
    return !fail_filter;
}
void ethernet_offload_off(const char *name) {
    assert(!offloads_disabled && !strcmp(name,macvlan ? "eth0" : expected));
    offloads_disabled=true;
}
void ethernet_offload_on(const char *name) {
    assert(offloads_disabled && !opened && !strcmp(name,!strcmp(expected,"eth1") ? "eth1" : "eth0"));
    offloads_disabled=false;
}
int main()
{
	char cfg[256]="VAXstation;;O[2],LANCE Ethernet,Disconnected,TAP;R[0],Reset;";
	vax_enet_menu(cfg,sizeof(cfg));
	assert(strstr(cfg,"O[4:3]") && strstr(cfg,",Yes;"));
	strcpy(cfg,"VAX750;;R[0],CPU reset;");
	vax_enet_menu(cfg,sizeof(cfg));
	assert(strstr(cfg,"O[19:17]"));
	strcpy(core,"MENU"); vax_enet_start(); vax_enet_poll(); assert(!mapped);
	strcpy(core,"VAXstation"); gate=1;
	ram[ID]=0x304e0101; ram[ID+1]=ka42.magic;
	vax_enet_start(); vax_enet_poll();
	assert(mapped==0x311fe000 && !opened && !ram[HEART]);
	ram[HEART]=900; ++ram[SEQ]; vax_enet_poll();
	assert(!opened && ram[HEART]==900);
	ram[HEART]=0; ++ram[SEQ]; incoming=true;
	for(int i=0;i<43;i++) packet[i]=i;
	vax_enet_poll();
	assert(opened && ram[HEART] && ram[RX]==64 && crc((uint8_t *)(ram+RX_DATA),64)==0x2144df1c);
	memcpy(ram+TX_DATA,ram+RX_DATA,64); ram[TX]=64;
	vax_enet_poll(); assert(sent && !ram[TX]);
	sent=false; ram[TX_DATA]^=1; ram[TX]=64; vax_enet_poll(); assert(!sent && !ram[TX]);
	ram[TX]=3000; vax_enet_poll(); assert(!sent && !ram[TX]);
	gate=0; vax_enet_poll(); assert(!opened && !ram[HEART] && closes==1);
	vax_enet_stop(); assert(!mapped);
	strcpy(core,"VAX750"); port=1; ram[ID+1]=ka750.magic;
	vax_enet_start(); ++ram[SEQ]; vax_enet_poll();
	assert(opened && mapped==0x30ffe000 && ram[HEART]);
	ram[ID]=0; ram[HEART]=111; vax_enet_poll();
	assert(!opened && closes==2 && ram[HEART]==111);
	vax_enet_stop();
	// Verify the same LAN choices that the Main menu injects on KA42.
	strcpy(core,"VAXstation");
	memset(ram,0,sizeof ram);
	ram[ID]=0x304e0101; ram[ID+1]=ka42.magic;
	gate=0; port=1; expected="vaxnet0";
	vax_enet_start(); ++ram[SEQ]; vax_enet_poll();
	assert(!opened && !macvlan);
	gate=1; fail_create=true; vax_enet_poll();
	assert(!opened && !macvlan && !ram[HEART]);
	fail_create=false; fail_private=true; retry_ms=0; vax_enet_poll();
	assert(private_calls==1 && !opened && !macvlan && !offloads_disabled && !ram[HEART]);
	fail_private=false; fail_filter=true; retry_ms=0; vax_enet_poll();
	assert(!opened && !macvlan && !offloads_disabled && !ram[HEART]);
	fail_filter=false; retry_ms=0; sent=false; incoming=true; vax_enet_poll();
	assert(opened && macvlan && ram[HEART] && ram[RX]==64);
	memcpy(ram+TX_DATA,ram+RX_DATA,64); ram[TX]=64; vax_enet_poll();
	assert(sent && !ram[TX]);
	gate=0; vax_enet_poll();
	assert(!opened && !macvlan && !offloads_disabled && !ram[HEART]);
	for (port=2; port<=3; ++port) {
		expected=port==2 ? "eth0" : "eth1";
		gate=1; ++ram[SEQ]; vax_enet_poll();
		assert(opened && !macvlan && ram[HEART]);
		gate=0; vax_enet_poll();
		assert(!opened && !offloads_disabled && !ram[HEART]);
	}
	assert(filtered==4 && private_calls==3);
	vax_enet_stop();
	puts("PASS VAX Main menus, TAP, macvlan, physical ports, cleanup, DMA mailbox and FCS");
}

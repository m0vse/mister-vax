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
#include "vax_enet.cpp"
int ethernet_open(const char *name, int) { assert(!strcmp(name,"tap0")); opened=true; return 1; }
void ethernet_close() { assert(opened); ++closes; opened=false; }
void ethernet_send(const uint8_t *data, int len) { assert(len==60 && !memcmp(data,packet,60)); sent=true; }
int ethernet_recv_nb(uint8_t *data, int) {
	if (!incoming) return 0;
	incoming=false;
	memcpy(data,packet,43);
	return 43;
}
int ethernet_macvlan_create(const char *, const char *, const uint8_t *) { assert(false); return 0; }
void ethernet_macvlan_delete(const char *) { assert(false); }
int ethernet_set_mac_filter_mcast(const uint8_t *) { assert(false); return 0; }
void ethernet_offload_off(const char *) { assert(false); }
void ethernet_offload_on(const char *) { assert(false); }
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
	puts("PASS VAX Main menus, core switching, helper coexistence, DMA mailbox and FCS");
}

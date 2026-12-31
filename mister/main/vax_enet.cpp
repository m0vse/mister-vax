// MiSTer Main host side of mister/deuna_mailbox.sv. Both VAX cores
// exchange complete Ethernet frames including the four-byte FCS.
#include "vax_enet.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#ifndef VAX_ENET_TEST
#include "../../user_io.h"
#include "../../shmem.h"
#endif

extern int ethernet_open(const char *, int);
extern void ethernet_close();
extern int ethernet_recv_nb(uint8_t *, int);
extern void ethernet_send(const uint8_t *, int);
extern int ethernet_macvlan_create(const char *, const char *, const uint8_t *);
extern void ethernet_macvlan_delete(const char *);
extern int ethernet_set_mac_filter_mcast(const uint8_t *);
extern void ethernet_offload_off(const char *);
extern void ethernet_offload_on(const char *);

namespace {
struct Board {
	const char *name;
	uint32_t base, magic;
	uint8_t mac[6];
};
const Board ka42 = {"VAXstation", 0x311fe000, 0x4b413432, {2,0,0,0,0x42,1}};
const Board ka750 = {"VAX750", 0x30ffe000, 0x4b413735, {2,0x56,0,7,0x50,1}};
const Board *board;
enum { TX=0, RX=2, HEART=4, ID=6, SEQ=8, TX_DATA=16, RX_DATA=1024, SIZE=8192 };
enum { OFF, TAP, MACVLAN, ETH0, ETH1 };
volatile uint32_t *mb;
int mode;
uint32_t seq, beat, observed;
uint64_t progress_ms, last_beat_ms, quiet_since, retry_ms;
bool live, child;
const char *offload;

uint64_t now_ms()
{
	timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return uint64_t(ts.tv_sec)*1000 + ts.tv_nsec/1000000;
}

bool signature()
{
	return mb && mb[ID]==0x304e0101 && mb[ID+1]==board->magic;
}

uint32_t crc(const uint8_t *p, int n)
{
	uint32_t c = ~0u;
	while (n--) {
		c ^= *p++;
		for (int i=0; i<8; ++i) c = (c>>1) ^ ((c&1) ? 0xedb88320u : 0);
	}
	return ~c;
}

void close_port()
{
	if (mode) ethernet_close();
	if (child) ethernet_macvlan_delete("vaxnet0");
	if (offload) ethernet_offload_on(offload);
	mode = OFF;
	child = false;
	offload = nullptr;
}

#ifndef VAX_ENET_TEST
bool use_private_macvlan()
{
	// Bridge mode returns a station's self-addressed frames to it.
	// VMS interprets that reflection as a duplicate MAC and rejects SE0.
	return system("ip link set dev vaxnet0 type macvlan mode private") == 0;
}
#endif

void open_port(int desired)
{
	const char *port = "tap0";
	if (desired != TAP) {
		port = desired==ETH1 ? "eth1" : "eth0";
		if (desired==MACVLAN) {
			if (!ethernet_macvlan_create(port, "vaxnet0", board->mac)) return;
			child = true;
			if (board == &ka42 && !use_private_macvlan()) {
				close_port();
				return;
			}
		}
		offload = port;
		ethernet_offload_off(port);
		if (child) port = "vaxnet0";
	}
	if (!ethernet_open(port, desired==ETH0 || desired==ETH1)) {
		close_port();
		return;
	}
	mode = desired;
	if (mode!=TAP && !ethernet_set_mac_filter_mcast(board->mac)) close_port();
}

void exchange()
{
	// Producer publishes length last. Never access a payload before its
	// length, or clear the slot before the complete payload was copied.
	uint8_t data[1520] = {};
	uint32_t len = mb[TX];
	if (len) {
		__sync_synchronize();
		if (len>=64 && len<=1518) {
			for (unsigned i=0; i<len; i+=4) {
				uint32_t word = mb[TX_DATA+i/4];
				memcpy(data+i, &word, 4);
			}
			uint32_t fcs;
			memcpy(&fcs, data+len-4, 4);
			if (crc(data, len-4)==fcs) ethernet_send(data, len-4);
		}
		__sync_synchronize();
		mb[TX] = 0;
	}
	if (mb[RX]) return;
	__sync_synchronize();
	int n = ethernet_recv_nb(data, sizeof(data));
	if (n<14 || n>1514) return;
	while (n<60) data[n++] = 0;
	uint32_t fcs = crc(data,n);
	memcpy(data+n, &fcs, 4);
	n += 4;
	for (int i=0; i<n; i+=4) {
		uint32_t word;
		memcpy(&word, data+i, 4);
		mb[RX_DATA+i/4] = word;
	}
	__sync_synchronize();
	mb[RX] = n;
}
}

// Add selectors for released RBFs without shifting existing status bits.
// On KA42 bit 2 remains the hardware gate. The new fields default to zero.
void vax_enet_menu(char *config, size_t capacity)
{
	const char *item = nullptr;
	if (!strncmp(config,"VAX750;",7) && !strstr(config,"[19:17]"))
		item = "O[19:17],DEUNA network,Off,tap0,macvlan,eth0,eth1;";
	if (!strncmp(config,"VAXstation;",11) && !strstr(config,"[4:3]")) {
		char *gate = strstr(config,"O[2],LANCE Ethernet,Disconnected,TAP;");
		if (gate) {
			memcpy(strstr(gate,",TAP;"), ",Yes;", 5);
			item = "O[4:3],Network port,tap0,macvlan,eth0,eth1;";
		}
	}
	if (item && strlen(config)+strlen(item)<capacity) strcat(config,item);
}

void vax_enet_stop()
{
	// Main can call stop after the next FPGA image has taken ownership of
	// DDR. Never write back to the old core here. Its lease expires itself.
	close_port();
	if (mb) shmem_unmap((void *)mb, SIZE);
	mb = nullptr;
	board = nullptr;
	live = false;
	beat = 0;
	retry_ms = last_beat_ms = 0;
}

void vax_enet_start()
{
	vax_enet_stop();
	const char *name = user_io_get_core_name(1);
	if (!strcmp(name,ka42.name)) board = &ka42;
	else if (!strcmp(name,ka750.name)) board = &ka750;
	else return;
	mb = (volatile uint32_t *)shmem_map(board->base,SIZE);
	if (!mb) return;
	seq = mb[SEQ];
	observed = mb[HEART];
	quiet_since = progress_ms = now_ms();
}

void vax_enet_poll()
{
	if (!mb) return;
	const uint64_t now = now_ms();
	if (!signature()) {
		if (mode) close_port();
		seq = mb[SEQ];
		live = false;
		beat = 0;
		return;
	}
	if (seq!=mb[SEQ]) {
		seq = mb[SEQ];
		progress_ms = now;
		live = true;
	}
	if (!live || now-progress_ms>500) {
		if (mode) close_port();
		live = false;
		return;
	}
	uint32_t heart = mb[HEART];
	if (heart!=observed) {
		observed = heart;
		quiet_since = now;
	}
	// Yield to an already running stand-alone helper.
	if (heart && heart!=beat && now-quiet_since<650) {
		if (mode) close_port();
		return;
	}
	int desired = board==&ka42 ? (user_io_status_get("[2]") ? 1+user_io_status_get("[4:3]") : 0)
	                           : user_io_status_get("[19:17]");
	if (desired>ETH1) desired = OFF;
	if (mode!=desired) {
		if (mode && heart==beat) mb[HEART] = 0;
		close_port();
		if (desired==OFF || now<retry_ms) return;
		retry_ms = now+1000;
		open_port(desired);
		if (!mode) return;
		last_beat_ms = 0;
		retry_ms = 0;
	}
	if (!mode) return;
	if (!last_beat_ms || now-last_beat_ms>=100) {
		last_beat_ms = now;
		observed = beat = uint32_t(now)|1u;
		mb[HEART] = beat;
	}
	exchange();
}

// Exercise the same DPI entry points in two independent processes.
#include <cassert>
#include <cstring>
extern "C" unsigned ka42_open(const char *);
extern "C" unsigned char ka42_read(unsigned, unsigned);
extern "C" void ka42_write(unsigned, unsigned, unsigned char);

int main(int argc, char **argv) {
    assert(argc == 3);
    assert(ka42_open(argv[1]) == 2);
    if (!std::strcmp(argv[2], "write")) {
        assert(ka42_read(1, 0) == 0);
        for (unsigned i = 0; i < 512; ++i) ka42_write(1, i, i ^ 0xb5);
        for (unsigned i = 0; i < 511; ++i) ka42_write(0, i, 0xff);
    }
    for (unsigned i = 0; i < 512; ++i) {
        assert(ka42_read(1, i) == ((i ^ 0xb5) & 255));
        assert(ka42_read(0, i) == 0);
    }
}

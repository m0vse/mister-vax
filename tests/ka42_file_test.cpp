// Exercise the same DPI entry points in two independent processes.
#include <cassert>
#include <cstring>
extern "C" unsigned ka42_open(const char *);
extern "C" unsigned ka42_open_readonly(const char *);
extern "C" unsigned char ka42_read(unsigned, unsigned);
extern "C" void ka42_write(unsigned, unsigned, unsigned char);

extern "C" unsigned ka42_open_secondary(const char *);
extern "C" unsigned char ka42_read_secondary(unsigned, unsigned);
extern "C" void ka42_write_secondary(unsigned, unsigned, unsigned char);

int main(int argc, char **argv) {
    if (argc == 4) {
        assert(ka42_open_readonly(argv[1]) == 2);
        if (!std::strcmp(argv[2], "alias")) {
            assert(ka42_open_secondary(argv[3]) == 0);
            return 0;
        }
        assert(ka42_open_secondary(argv[3]) == 2);
        assert(ka42_read(1, 0) == 0xb5);
        assert(ka42_read_secondary(1, 0) == 0);
        for (unsigned i = 0; i < 512; ++i) ka42_write_secondary(1, i, i ^ 0x36);
        assert(ka42_read_secondary(1, 0) == 0x36);
        assert(ka42_read(1, 0) == 0xb5);
        return 0;
    }
    assert(argc == 3);
    if (!std::strcmp(argv[2], "read")) assert(ka42_open_readonly(argv[1]) == 2);
    else assert(ka42_open(argv[1]) == 2);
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

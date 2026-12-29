// Simulation backing store for independent raw DKA0 and DKA100 images. No raw host devices.
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/file.h>
#include <unistd.h>

struct Image {
    int fd = -1;
    uint32_t count, cached = UINT32_MAX;
    unsigned char input[512], output[512];

    unsigned open_image(const char *path, bool readonly) {
        struct stat st;
        fd = open(path, (readonly ? O_RDONLY : O_RDWR) | O_NOFOLLOW);
        if (fd < 0 || fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_size <= 0 ||
            st.st_size % 512 || st.st_size / 512 > UINT32_MAX || flock(fd, (readonly ? LOCK_SH : LOCK_EX) | LOCK_NB))
            return 0;
        return count = st.st_size / 512;
    }

    unsigned char read_byte(unsigned sector, unsigned offset) {
        if (sector >= count || offset >= 512) std::abort();
        if (cached != sector) {
            if (pread(fd, input, sizeof input, off_t(sector)*512) != sizeof input) {
                std::perror("SCSI disk read");
                std::exit(1);
            }
            cached = sector;
        }
        return input[offset];
    }

    void write_byte(unsigned sector, unsigned offset, unsigned char data) {
        if (sector >= count || offset >= 512) std::abort();
        output[offset] = data;
        // A bus reset mid-sector leaves the previous disk contents intact.
        if (offset == 511) {
            if (pwrite(fd, output, sizeof output, off_t(sector)*512) != sizeof output || fsync(fd)) {
                std::perror("SCSI disk write");
                std::exit(1);
            }
            cached = UINT32_MAX;
        }
    }
};

static Image primary, secondary;

extern "C" unsigned ka42_open(const char *path) {
    return primary.open_image(path, false);
}

extern "C" unsigned ka42_open_readonly(const char *path) {
    return primary.open_image(path, true);
}

extern "C" unsigned ka42_open_secondary(const char *path) {
    return secondary.open_image(path, false);
}

extern "C" unsigned char ka42_read(unsigned sector, unsigned offset) {
    return primary.read_byte(sector, offset);
}

extern "C" unsigned char ka42_read_secondary(unsigned sector, unsigned offset) {
    return secondary.read_byte(sector, offset);
}

extern "C" void ka42_write(unsigned sector, unsigned offset, unsigned char data) {
    primary.write_byte(sector, offset, data);
}

extern "C" void ka42_write_secondary(unsigned sector, unsigned offset, unsigned char data) {
    secondary.write_byte(sector, offset, data);
}

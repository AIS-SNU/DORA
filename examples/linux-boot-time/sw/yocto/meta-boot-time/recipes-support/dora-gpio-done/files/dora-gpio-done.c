#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define GPIO_BASE       0x10010000UL
#define GPIO_OUTPUT_EN  0x08UL
#define GPIO_OUTPUT_VAL 0x0cUL
#define GPIO_DONE_MASK  0x00000001U

int main(void)
{
    const long page_size = sysconf(_SC_PAGESIZE);
    off_t page_base;
    size_t page_offset;
    int fd;
    void *mapping;
    volatile uint32_t *gpio;

    if (page_size <= 0) {
        fprintf(stderr, "dora-gpio-done: invalid page size\n");
        return 1;
    }

    page_base = (off_t)(GPIO_BASE & ~((unsigned long)page_size - 1UL));
    page_offset = (size_t)(GPIO_BASE - (unsigned long)page_base);

    fd = open("/dev/mem", O_RDWR | O_SYNC);
    if (fd < 0) {
        fprintf(stderr, "dora-gpio-done: open /dev/mem: %s\n", strerror(errno));
        return 1;
    }

    mapping = mmap(NULL, (size_t)page_size, PROT_READ | PROT_WRITE,
                   MAP_SHARED, fd, page_base);
    if (mapping == MAP_FAILED) {
        fprintf(stderr, "dora-gpio-done: mmap GPIO: %s\n", strerror(errno));
        close(fd);
        return 1;
    }

    gpio = (volatile uint32_t *)((char *)mapping + page_offset);
    gpio[GPIO_OUTPUT_EN / sizeof(uint32_t)] |= GPIO_DONE_MASK;
    __sync_synchronize();
    gpio[GPIO_OUTPUT_VAL / sizeof(uint32_t)] |= GPIO_DONE_MASK;
    __sync_synchronize();

    if ((gpio[GPIO_OUTPUT_EN / sizeof(uint32_t)] & GPIO_DONE_MASK) == 0 ||
        (gpio[GPIO_OUTPUT_VAL / sizeof(uint32_t)] & GPIO_DONE_MASK) == 0) {
        fprintf(stderr, "dora-gpio-done: GPIO register readback failed\n");
        munmap(mapping, (size_t)page_size);
        close(fd);
        return 1;
    }

    munmap(mapping, (size_t)page_size);
    close(fd);
    return 0;
}

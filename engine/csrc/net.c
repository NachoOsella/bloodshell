// Network: kernel notifications when an interface, an address or a route changes (rtnetlink), and the
// IPv4 address of an interface.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <arpa/inet.h>
#include <errno.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <net/if.h>
#include <stdint.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>

int32_t bs_net_watch(void) {
    int fd = socket(AF_NETLINK, SOCK_RAW | SOCK_CLOEXEC | SOCK_NONBLOCK, NETLINK_ROUTE);
    struct sockaddr_nl a = {.nl_family = AF_NETLINK, .nl_groups = RTMGRP_LINK | RTMGRP_IPV4_IFADDR | RTMGRP_IPV4_ROUTE};
    if (fd >= 0 && bind(fd, (struct sockaddr *)&a, sizeof a) < 0) { close(fd); return -1; }
    return fd;
}
// Empties the queue: what matters is that something changed, not what.
// ENOBUFS means there were so many notifications that some were lost.
void bs_net_drain(int32_t fd) {
    char buf[8192];
    while (recv(fd, buf, sizeof buf, 0) > 0 || errno == ENOBUFS || errno == EINTR) {}
}
// Writes the address as text and returns its length, or 0 if it has none.
int32_t bs_net_address(const uint8_t *name, size_t len, uint8_t *out, size_t cap) {
    struct ifreq r = {0};
    if (len == 0 || len >= sizeof r.ifr_name || cap < INET_ADDRSTRLEN) return 0;
    memcpy(r.ifr_name, name, len);
    int fd = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return 0;
    int rc = ioctl(fd, SIOCGIFADDR, &r);
    close(fd);
    if (rc < 0 || !inet_ntop(AF_INET, &((struct sockaddr_in *)&r.ifr_addr)->sin_addr, (char *)out, (socklen_t)cap)) return 0;
    return (int32_t)strlen((char *)out);
}

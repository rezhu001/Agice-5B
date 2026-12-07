// SPDX-License-Identifier: MIT
// Android/Linux nl80211 admission test for an existing, idle P2P Group Owner.
// No interface creation, beacon, scan, country change, or driver override.
#include <errno.h>
#include <limits.h>
#include <linux/genetlink.h>
#include <linux/nl80211.h>
#include <net/if.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

static volatile sig_atomic_t stop;
static void stopping(int sig) { (void)sig; stop = 1; }
static int fd;
static uint16_t family;
static uint32_t seq, idx, phy;
static uint64_t wdev;
static union { struct nlmsghdr h; unsigned char bytes[65536]; } packet;

static void begin(uint16_t type, uint8_t cmd, int ack)
{
    memset(&packet, 0, sizeof(packet));
    packet.h.nlmsg_type = type;
    packet.h.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN);
    packet.h.nlmsg_flags = NLM_F_REQUEST | (ack ? NLM_F_ACK : 0);
    packet.h.nlmsg_seq = ++seq;
    struct genlmsghdr *g = NLMSG_DATA(&packet.h);
    g->cmd = cmd;
    g->version = 1;
}

// Only fixed-size attributes (at most 8 bytes) are sent by this program.
static void put(uint16_t type, const void *value, size_t size)
{
    struct nlattr *a = (void *)(packet.bytes + packet.h.nlmsg_len);
    a->nla_type = type;
    a->nla_len = NLA_HDRLEN + size;
    if (size) memcpy((char *)a + NLA_HDRLEN, value, size);
    packet.h.nlmsg_len += NLA_ALIGN(a->nla_len);
}
static void u32(uint16_t type, uint32_t v) { put(type, &v, sizeof(v)); }

// One unicast request at a time. Reject unrelated, short or truncated replies.
static int exchange(void)
{
    const uint16_t type = packet.h.nlmsg_type;
    const int ack = packet.h.nlmsg_flags & NLM_F_ACK;
    struct sockaddr_nl peer = { .nl_family = AF_NETLINK };
    if (sendto(fd, packet.bytes, packet.h.nlmsg_len, 0,
               (struct sockaddr *)&peer, sizeof(peer)) < 0) return -errno;
    socklen_t len = sizeof(peer);
    ssize_t n = recvfrom(fd, packet.bytes, sizeof(packet.bytes), MSG_TRUNC,
                         (struct sockaddr *)&peer, &len);
    if (n < 0) return -errno;
    if ((size_t)n > sizeof(packet.bytes) || len < sizeof(peer) || peer.nl_pid ||
        !NLMSG_OK(&packet.h, n) || packet.h.nlmsg_seq != seq) return -EPROTO;
    if (packet.h.nlmsg_type == NLMSG_ERROR) {
        if (packet.h.nlmsg_len < NLMSG_LENGTH(sizeof(struct nlmsgerr))) return -EPROTO;
        int e = ((struct nlmsgerr *)NLMSG_DATA(&packet.h))->error;
        return e ? e : (ack ? 0 : -EPROTO);
    }
    return (!ack && packet.h.nlmsg_type == type &&
            packet.h.nlmsg_len >= NLMSG_LENGTH(GENL_HDRLEN)) ? 0 : -EPROTO;
}

// Copy a value prefix, allowing the optional NUL in two-letter country codes.
static int get(uint16_t type, void *out, size_t size)
{
    size_t off = NLMSG_LENGTH(GENL_HDRLEN);
    while (off + NLA_HDRLEN <= packet.h.nlmsg_len) {
        const struct nlattr *a = (const void *)(packet.bytes + off);
        if (a->nla_len < NLA_HDRLEN || off + a->nla_len > packet.h.nlmsg_len)
            return -EPROTO;
        if ((a->nla_type & NLA_TYPE_MASK) == type) {
            if (a->nla_len < NLA_HDRLEN + size) return -EPROTO;
            if (size) memcpy(out, packet.bytes + off + NLA_HDRLEN, size);
            return 0;
        }
        off += NLA_ALIGN(a->nla_len);
    }
    return -ENOENT;
}

static int check_go(int first, int idle)
{
    uint32_t type, id, radio, freq;
    uint64_t device;
    begin(family, NL80211_CMD_GET_INTERFACE, 0);
    u32(NL80211_ATTR_IFINDEX, idx);
    int r = exchange();
    if (r) return r;
    if (get(NL80211_ATTR_IFINDEX, &id, sizeof(id)) || id != idx ||
        get(NL80211_ATTR_IFTYPE, &type, sizeof(type)) ||
        get(NL80211_ATTR_WIPHY, &radio, sizeof(radio)) ||
        get(NL80211_ATTR_WDEV, &device, sizeof(device))) return -EPROTO;
    if (type != NL80211_IFTYPE_P2P_GO) {
        fprintf(stderr, "Refusing iftype=%u. Supply a real P2P_GO interface.\n", type);
        return -EOPNOTSUPP;
    }
    if (!first && (device != wdev || radio != phy)) return -ENODEV;
    phy = radio;
    wdev = device;
    int ssid = get(NL80211_ATTR_SSID, NULL, 0);
    int channel = get(NL80211_ATTR_WIPHY_FREQ, &freq, sizeof(freq));
    if ((ssid && ssid != -ENOENT) || (channel && channel != -ENOENT))
        return -EPROTO;
    if (idle && (!ssid || !channel)) {
        fprintf(stderr, "The interface already has an SSID or channel. Use an idle test GO.\n");
        return -EBUSY;
    }
    if (!channel && freq != 5180) return -EXDEV;
    return 0;
}

static int check_region(int per_radio, int verbose)
{
    char cc[3] = {0};
    uint32_t radio;
    begin(family, NL80211_CMD_GET_REG, 0);
    if (per_radio) u32(NL80211_ATTR_WIPHY, phy);
    int r = exchange();
    if (r) return r;
    if (get(NL80211_ATTR_REG_ALPHA2, cc, 2)) return -EPROTO;
    if (per_radio && (get(NL80211_ATTR_WIPHY, &radio, sizeof(radio)) ||
                      radio != phy)) return -ENODATA;
    if (verbose) printf("%s region=%s\n", per_radio ? "Radio" : "Global", cc);
    if (!strcmp(cc, "CN") || (!per_radio && !strcmp(cc, "00"))) return 0;
    fprintf(stderr, "Unexpected %s region %s. Require radio CN and global CN or 00.\n",
            per_radio ? "radio" : "global", cc);
    return -EPERM;
}

static int validate(int first, int idle)
{
    int r = check_go(first, idle);
    if (!r) r = check_region(0, first);
    if (!r) r = check_region(1, first);
    return r;
}

static int indoor_hint(void)
{
    begin(family, NL80211_CMD_REQ_SET_REG, 1);
    u32(NL80211_ATTR_USER_REG_HINT_TYPE, NL80211_USER_REG_HINT_INDOOR);
    put(NL80211_ATTR_SOCKET_OWNER, NULL, 0);
    put(NL80211_ATTR_REG_INDOOR, NULL, 0);
    return exchange();
}

static int preset(void)
{
    begin(family, NL80211_CMD_SET_WIPHY, 1);
    u32(NL80211_ATTR_IFINDEX, idx);
    u32(NL80211_ATTR_WIPHY_FREQ, 5180);
    u32(NL80211_ATTR_CHANNEL_WIDTH, NL80211_CHAN_WIDTH_80);
    u32(NL80211_ATTR_CENTER_FREQ1, 5210);
    return exchange();
}

static int usage(const char *name)
{
    fprintf(stderr, "Usage: %s --baseline IFACE\n"
            "       %s --indoor-cn [--timeout SECONDS] IFACE\n"
            "--indoor-cn confirms actual indoor operation in mainland China.\n"
            "Use a dedicated idle P2P_GO and no other indoor-hint owner.\n", name, name);
    return 2;
}

int main(int argc, char **argv)
{
    int seconds = 0;
    if (argc != 3 && argc != 5) return usage(argv[0]);
    const int indoor = !strcmp(argv[1], "--indoor-cn");
    if (!indoor && (strcmp(argv[1], "--baseline") || argc != 3)) return usage(argv[0]);
    if (argc == 5) {
        char *end;
        errno = 0;
        long x = strtol(argv[3], &end, 10);
        if (strcmp(argv[2], "--timeout") || errno || *end || x <= 0 || x > INT_MAX)
            return usage(argv[0]);
        seconds = (int)x;
    }
    const char *name = argv[argc - 1];
    setvbuf(stdout, NULL, _IOLBF, 0);
    idx = if_nametoindex(name);
    if (!idx) { perror("if_nametoindex"); return 2; }
    struct sigaction sa = { .sa_handler = stopping };
    sigemptyset(&sa.sa_mask);
    if (sigaction(SIGINT, &sa, NULL) || sigaction(SIGTERM, &sa, NULL) ||
        sigaction(SIGHUP, &sa, NULL)) { perror("sigaction"); return 1; }
    fd = socket(AF_NETLINK, SOCK_RAW | SOCK_CLOEXEC, NETLINK_GENERIC);
    if (fd < 0) { perror("netlink socket"); return 1; }
    struct timeval tv = { .tv_sec = 3 };
    if (setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv))) {
        perror("SO_RCVTIMEO"); close(fd); return 1;
    }
    const char *stage = "resolve nl80211";
    int hinted = 0;
    begin(GENL_ID_CTRL, CTRL_CMD_GETFAMILY, 0);
    put(CTRL_ATTR_FAMILY_NAME, "nl80211", sizeof("nl80211"));
    int r = exchange();
    if (!r) r = get(CTRL_ATTR_FAMILY_ID, &family, sizeof(family));
    if (r) goto done;
    stage = "validate idle GO and regions";
    if ((r = validate(1, 1))) goto done;
    printf("P2P_GO %s ifindex=%u phy=%u\n", name, idx, phy);
    if (indoor) {
        stage = "socket-owned indoor hint";
        if (stop) { r = -EINTR; goto done; }
        if ((r = indoor_hint())) goto done;
        hinted = 1;
        puts("Indoor hint acknowledged. It affects the whole system while held.");
        stage = "recheck GO and regions";
        if ((r = validate(0, 1))) goto done;
    } else {
        puts("Baseline sends no indoor hint. Other processes may affect the result.");
    }
    stage = "SET_WIPHY 5180/80 center 5210";
    if (stop) { r = -EINTR; goto done; }
    if ((r = preset())) goto done;
    puts("PRESET ACCEPTED. No beacon was requested. Broadcast and throughput remain untested.");
    if (indoor) {
        struct timespec start, now;
        stage = "monitor GO, region and timeout";
        if (clock_gettime(CLOCK_MONOTONIC, &start)) { r = -errno; goto done; }
        printf("Holding socket. Ctrl+C releases it. Timeout seconds=%d (0 means none).\n", seconds);
        while (!stop) {
            sleep(1);
            if (stop) break;
            if (clock_gettime(CLOCK_MONOTONIC, &now)) { r = -errno; break; }
            time_t elapsed = now.tv_sec - start.tv_sec - (now.tv_nsec < start.tv_nsec);
            if (seconds && elapsed >= seconds) break;
            r = validate(0, 0);
            if (r == -EINTR && stop) r = 0;
            if (r) break;
        }
    }
done:
    close(fd);
    if (hinted) puts("Owner socket closed. No persistent country or driver setting was written.");
    if (r) fprintf(stderr, "%s failed (%d): %s\n", stage, r, strerror(-r));
    return r ? 1 : 0;
}

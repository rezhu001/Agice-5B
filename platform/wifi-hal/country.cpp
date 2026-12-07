#include "country.h"

#include <android/log.h>
#include <errno.h>
#include <linux/genetlink.h>
#include <linux/nl80211.h>
#include <net/if.h>
#include <poll.h>
#include <stdint.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

namespace {
constexpr char tag[] = "Rock5BCountry";

int64_t now_ms() {
    timespec t{};
    clock_gettime(CLOCK_MONOTONIC, &t);
    return int64_t(t.tv_sec) * 1000 + t.tv_nsec / 1000000;
}

struct Domain {
    char global[3] = "--";
    char phy[3] = "--";
};

// The descriptor is private to one call. Only one request is pending at a time.
struct Client {
    int fd = socket(AF_NETLINK, SOCK_RAW | SOCK_CLOEXEC | SOCK_NONBLOCK, NETLINK_GENERIC);
    const int64_t deadline = now_ms() + 800;
    uint32_t seq = 0;
    uint16_t family = 0;
    uint32_t phy = UINT32_MAX;
    Domain observed;

    ~Client() { if (fd >= 0) close(fd); }

    int parse(uint8_t request, const nlmsghdr* n) {
        if (n->nlmsg_len < NLMSG_LENGTH(GENL_HDRLEN)) return -EPROTO;
        const auto* p = static_cast<const uint8_t*>(NLMSG_DATA(n)) + GENL_HDRLEN;
        size_t left = n->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN);
        uint32_t id = UINT32_MAX;
        char alpha[3]{};
        while (left) {
            if (left < NLA_HDRLEN) return -EPROTO;
            const auto* a = reinterpret_cast<const nlattr*>(p);
            const size_t size = NLA_ALIGN(a->nla_len);
            if (a->nla_len < NLA_HDRLEN || size > left) return -EPROTO;
            const size_t len = a->nla_len - NLA_HDRLEN;
            const auto* data = p + NLA_HDRLEN;
            const unsigned type = a->nla_type & NLA_TYPE_MASK;
            if (n->nlmsg_type == GENL_ID_CTRL) {
                if (type == CTRL_ATTR_FAMILY_ID && len == sizeof(family))
                    memcpy(&family, data, len);
            } else if (type == NL80211_ATTR_WIPHY) {
                if (len != sizeof(id)) return -EPROTO;
                memcpy(&id, data, len);
            } else if (type == NL80211_ATTR_REG_ALPHA2) {
                if (len < 2) return -EPROTO;
                memcpy(alpha, data, 2);
            }
            p += size;
            left -= size;
        }
        if (n->nlmsg_type == GENL_ID_CTRL) return family ? 0 : -ENOENT;
        if (request == NL80211_CMD_GET_INTERFACE) {
            phy = id;
            return phy == UINT32_MAX ? -ENODEV : 0;
        }
        if (request != NL80211_CMD_GET_REG || !alpha[0]) return -EPROTO;
        if (id == UINT32_MAX) memcpy(observed.global, alpha, sizeof(alpha));
        else if (id == phy) memcpy(observed.phy, alpha, sizeof(alpha));
        return 0;
    }

    int exchange(uint16_t group, uint8_t cmd, unsigned flags,
                 uint16_t type = 0, const void* value = nullptr, size_t len = 0) {
        alignas(nlmsghdr) uint8_t buf[16384]{};
        auto* h = reinterpret_cast<nlmsghdr*>(buf);
        h->nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN);
        h->nlmsg_type = group;
        h->nlmsg_flags = NLM_F_REQUEST | flags;
        h->nlmsg_seq = ++seq;
        auto* g = static_cast<genlmsghdr*>(NLMSG_DATA(h));
        g->cmd = cmd;
        g->version = 1;
        if (type) {
            if (len > 32) return -EINVAL;
            auto* a = reinterpret_cast<nlattr*>(buf + h->nlmsg_len);
            a->nla_type = type;
            a->nla_len = NLA_HDRLEN + len;
            memcpy(buf + h->nlmsg_len + NLA_HDRLEN, value, len);
            h->nlmsg_len += NLA_ALIGN(a->nla_len);
        }
        sockaddr_nl peer{};
        peer.nl_family = AF_NETLINK;
        if (sendto(fd, buf, h->nlmsg_len, 0, reinterpret_cast<sockaddr*>(&peer),
                   sizeof(peer)) < 0) return -errno;
        for (;;) {
            const int remaining = int(deadline - now_ms());
            if (remaining <= 0) return -ETIMEDOUT;
            pollfd wait{fd, POLLIN, 0};
            const int status = poll(&wait, 1, remaining);
            if (status < 0 && errno == EINTR) continue;
            if (status <= 0) return status == 0 ? -ETIMEDOUT : -errno;
            socklen_t plen = sizeof(peer);
            const ssize_t got = recvfrom(fd, buf, sizeof(buf), MSG_TRUNC,
                                         reinterpret_cast<sockaddr*>(&peer), &plen);
            if (got < 0 && (errno == EINTR || errno == EAGAIN)) continue;
            if (got < 0) return -errno;
            if (!got || size_t(got) > sizeof(buf)) return -EMSGSIZE;
            if (plen != sizeof(peer) || peer.nl_pid != 0) continue;
            unsigned left = unsigned(got);
            for (auto* n = h; NLMSG_OK(n, left); n = NLMSG_NEXT(n, left)) {
                if (NLMSG_ALIGN(n->nlmsg_len) > left) return -EPROTO;
                if (n->nlmsg_seq != seq) continue;
                if (n->nlmsg_flags & NLM_F_DUMP_INTR) return -EAGAIN;
                if (n->nlmsg_type == NLMSG_ERROR || n->nlmsg_type == NLMSG_DONE) {
                    int result = 0;
                    if (n->nlmsg_len >= NLMSG_LENGTH(sizeof(result)))
                        memcpy(&result, NLMSG_DATA(n), sizeof(result));
                    else if (n->nlmsg_type == NLMSG_ERROR) return -EPROTO;
                    if (result) return result;
                    if (n->nlmsg_type == NLMSG_DONE)
                        return (flags & NLM_F_DUMP) ? 0 : -EPROTO;
                    if (flags & NLM_F_ACK) return 0;
                    continue;
                }
                if (n->nlmsg_type != group || (flags & NLM_F_ACK)) return -EPROTO;
                int err = parse(cmd, n);
                if (err || !(flags & NLM_F_DUMP)) return err;
            }
            if (left) return -EPROTO;
        }
    }

    int apply(const char* iface, const char* code) {
        if (fd < 0) return -errno;
        const uint32_t index = if_nametoindex(iface);
        if (!index) return -ENODEV;
        int err = exchange(GENL_ID_CTRL, CTRL_CMD_GETFAMILY, 0,
                           CTRL_ATTR_FAMILY_NAME, "nl80211", sizeof("nl80211"));
        if (err) return err;
        err = exchange(family, NL80211_CMD_GET_INTERFACE, 0,
                       NL80211_ATTR_IFINDEX, &index, sizeof(index));
        if (err) return err;
        err = exchange(family, NL80211_CMD_REQ_SET_REG, NLM_F_ACK,
                       NL80211_ATTR_REG_ALPHA2, code, 3);
        if (err) return err;

        // ACK means the kernel queued a hint. AX210 manages its own region.
        // A dump also works before the firmware has published a private domain.
        do {
            observed = Domain{};
            err = exchange(family, NL80211_CMD_GET_REG, NLM_F_DUMP);
            if (err && err != -EAGAIN) return err;
            if (!err && !strcmp(code, observed.global) && !strcmp(code, observed.phy))
                return if_nametoindex(iface) == index ? 0 : -ENODEV;
            if (now_ms() + 50 >= deadline) break;
            usleep(50000);
        } while (true);
        return -EAGAIN;
    }
};

wifi_error map_error(int rc) {
    switch (rc) {
        case 0: return WIFI_SUCCESS;
        case -EINVAL: return WIFI_ERROR_INVALID_ARGS;
        case -EOPNOTSUPP: return WIFI_ERROR_NOT_SUPPORTED;
        case -ETIMEDOUT: return WIFI_ERROR_TIMED_OUT;
        case -EBUSY: return WIFI_ERROR_BUSY;
        case -EAGAIN: case -ENODEV: case -ENOENT: return WIFI_ERROR_NOT_AVAILABLE;
        default: return WIFI_ERROR_UNKNOWN;
    }
}
}  // namespace

wifi_error ax210_set_country(const char* iface, const char* code) {
    if (!iface || !code || strnlen(code, 3) != 2) return WIFI_ERROR_INVALID_ARGS;
    char normalized[3] = {code[0], code[1], 0};
    if (strcmp(normalized, "00")) {
        for (int i = 0; i < 2; ++i) {
            char& c = normalized[i];
            if (c >= 'a' && c <= 'z') c -= 'a' - 'A';
            if (c < 'A' || c > 'Z') return WIFI_ERROR_INVALID_ARGS;
        }
    }
    Client client;
    const int rc = client.apply(iface, normalized);
    __android_log_print(rc ? ANDROID_LOG_WARN : ANDROID_LOG_INFO, tag,
                        "iface=%s requested=%s global=%s phy=%u actual=%s result=%d",
                        iface, normalized, client.observed.global, unsigned(client.phy),
                        client.observed.phy, rc);
    return map_error(rc);
}

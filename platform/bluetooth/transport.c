#include "transport.h"

#include <android/log.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define TAG "Rock5bAx210Bt"
#define INFO(...) __android_log_print(ANDROID_LOG_INFO, TAG, __VA_ARGS__)
#define ERROR(...) __android_log_print(ANDROID_LOG_ERROR, TAG, __VA_ARGS__)

enum { BT_PROTO_HCI = 1, HCI_USER_CHANNEL = 1, MAX_FRAME = 1 + 4 + 65535 };
struct hci_address { sa_family_t family; uint16_t device; uint16_t channel; };
static struct {
    int host, bridge, hci, stop;
    pthread_t outbound, inbound;
    bool outbound_started, inbound_started;
} link_state = { .host = -1, .bridge = -1, .hci = -1, .stop = -1 };

static int64_t milliseconds(void) {
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    return (int64_t)time.tv_sec * 1000 + time.tv_nsec / 1000000;
}

static bool attribute_is(const char *base, const char *name, const char *expected) {
    char path[PATH_MAX], value[40];
    if (snprintf(path, sizeof(path), "%s/%s", base, name) >= (int)sizeof(path)) return false;
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    ssize_t n = TEMP_FAILURE_RETRY(read(fd, value, sizeof(value) - 1));
    close(fd);
    if (n <= 0) return false;
    value[n] = '\0';
    value[strcspn(value, "\r\n")] = '\0';
    return strcmp(value, expected) == 0;
}

int ax210_power(bool on) {
    DIR *dir = opendir("/sys/class/rfkill");
    if (!dir) return -1;
    struct dirent *entry;
    int error = ENODEV, result = -1;
    while ((entry = readdir(dir)) != NULL) {
        char base[PATH_MAX], path[PATH_MAX];
        if (entry->d_name[0] == '.') continue;
        snprintf(base, sizeof(base), "/sys/class/rfkill/%s", entry->d_name);
        if (!attribute_is(base, "name", "bt_default") || !attribute_is(base, "type", "bluetooth")) continue;
        if (snprintf(path, sizeof(path), "%s/state", base) >= (int)sizeof(path)) break;
        int fd = open(path, O_WRONLY | O_CLOEXEC);
        if (fd >= 0) {
            if (TEMP_FAILURE_RETRY(write(fd, on ? "1" : "0", 1)) == 1) result = 0;
            error = errno;
            close(fd);
        } else {
            error = errno;
        }
        break;
    }
    closedir(dir);
    if (result < 0) ERROR("rfkill power %d: %s", on, strerror(error));
    return result;
}

static int intel_index(void) {
    DIR *dir = opendir("/sys/class/bluetooth");
    if (!dir) return -1;
    int found = -1;
    struct dirent *entry;
    while ((entry = readdir(dir)) != NULL) {
        unsigned int index;
        char extra, base[PATH_MAX];
        if (sscanf(entry->d_name, "hci%u%c", &index, &extra) != 1 || index >= UINT16_MAX) continue;
        snprintf(base, sizeof(base), "/sys/class/bluetooth/%s/device/..", entry->d_name);
        if (attribute_is(base, "idVendor", "8087") && attribute_is(base, "idProduct", "0032")) {
            found = (int)index;
            break;
        }
    }
    closedir(dir);
    return found;
}

static bool check_controller(int fd) {
    const uint8_t read_version[] = {1, 1, 0x10, 0};
    if (TEMP_FAILURE_RETRY(send(fd, read_version, sizeof(read_version), MSG_NOSIGNAL)) != sizeof(read_version))
        return false;
    int64_t end = milliseconds() + 1500;
    for (;;) {
        int remaining = (int)(end - milliseconds());
        struct pollfd p = { .fd = fd, .events = POLLIN };
        if (remaining <= 0 || TEMP_FAILURE_RETRY(poll(&p, 1, remaining)) <= 0) return false;
        uint8_t event[258];
        ssize_t n = TEMP_FAILURE_RETRY(recv(fd, event, sizeof(event), 0));
        if (n <= 0) return false;
        if (n >= 15 && event[0] == 4 && event[1] == 0x0e && event[4] == 1 && event[5] == 0x10) {
            if (event[6] || event[11] != 2 || event[12] != 0) return false;
            INFO("Intel controller ready, HCI version 0x%02x", event[7]);
            return true;
        }
    }
}

static int open_controller(void) {
    int error = ENODEV;
    int64_t end = milliseconds() + 8500;
    do {
        int index = intel_index();
        if (index >= 0) {
            int fd = socket(AF_BLUETOOTH, SOCK_RAW | SOCK_CLOEXEC, BT_PROTO_HCI);
            if (fd < 0) { error = errno; break; }
            struct hci_address address = {AF_BLUETOOTH, (uint16_t)index, HCI_USER_CHANNEL};
            if (bind(fd, (struct sockaddr *)&address, sizeof(address)) == 0) {
                if (check_controller(fd)) return fd;
                close(fd);
                error = EIO;
                break;
            }
            error = errno;
            close(fd);
            if (error == EACCES || error == EPERM) break;
        }
        usleep(80000);
    } while (milliseconds() < end);
    ERROR("Could not open Intel HCI user channel: %s", strerror(error));
    return -1;
}

/* The Android H4 reader consumes a stream. The Linux HCI user channel
 * consumes complete packets. Give each direction its own cancellable pump. */
static bool ready(int fd, short events) {
    struct pollfd p[] = {{ .fd=link_state.stop, .events=POLLIN }, { .fd=fd, .events=events }};
    return TEMP_FAILURE_RETRY(poll(p, 2, -1)) > 0 && !p[0].revents && (p[1].revents & events);
}

static bool stream_read(uint8_t *out, size_t size) {
    while (size) {
        if (!ready(link_state.bridge, POLLIN)) return false;
        ssize_t n = TEMP_FAILURE_RETRY(recv(link_state.bridge, out, size, MSG_DONTWAIT));
        if (n < 0 && errno == EAGAIN) continue;
        if (n <= 0) return false;
        out += n;
        size -= (size_t)n;
    }
    return true;
}

static bool send_frame(int fd, const uint8_t *buf, size_t size, bool packet) {
    while (size) {
        if (!ready(fd, POLLOUT)) return false;
        ssize_t n = TEMP_FAILURE_RETRY(send(fd, buf, size, MSG_DONTWAIT | MSG_NOSIGNAL));
        if (n < 0 && errno == EAGAIN) continue;
        if (n <= 0 || (packet && (size_t)n != size)) return false;
        buf += n;
        size -= (size_t)n;
    }
    return true;
}

static void signal_stop(void) {
    eventfd_t one = 1;
    if (link_state.stop >= 0) (void)eventfd_write(link_state.stop, one);
    if (link_state.bridge >= 0) (void)shutdown(link_state.bridge, SHUT_RDWR);
}

static void *host_to_controller(void *unused) {
    (void)unused;
    uint8_t frame[MAX_FRAME];
    while (stream_read(frame, 1)) {
        unsigned int header, payload;
        switch (frame[0]) {
        case 1: case 3: header = 3; break; /* command, SCO */
        case 2: case 5: header = 4; break; /* ACL, ISO */
        default: ERROR("Unexpected outbound H4 type %u", frame[0]); goto done;
        }
        if (!stream_read(frame + 1, header)) break;
        payload = frame[3];
        if (header == 4) payload |= (unsigned int)frame[4] << 8;
        if (frame[0] == 5) payload &= 0x3fff;
        if (!stream_read(frame + 1 + header, payload) ||
            !send_frame(link_state.hci, frame, 1 + header + payload, true)) break;
    }
done:
    signal_stop();
    return NULL;
}

static void limit_command_window(uint8_t *frame, size_t size) {
    /* This AX210 sometimes produces just one completion for two simultaneous
     * Write Scan Enable commands. Offer the H4 client one command slot, as
     * the kernel HCI command scheduler does. Preserve zero credits, opcodes
     * and the actual completion status reported by the controller. */
    if (frame[0] != 4) return;
    if (size >= 6 && frame[1] == 0x0e && frame[2] >= 3 && frame[3] > 1)
        frame[3] = 1;
    if (size >= 7 && frame[1] == 0x0f && frame[2] >= 4 && frame[4] > 1)
        frame[4] = 1;
}

static void *controller_to_host(void *unused) {
    (void)unused;
    uint8_t frame[MAX_FRAME];
    while (ready(link_state.hci, POLLIN)) {
        ssize_t n = TEMP_FAILURE_RETRY(recv(link_state.hci, frame, sizeof(frame), MSG_DONTWAIT | MSG_TRUNC));
        if (n < 0 && errno == EAGAIN) continue;
        if (n <= 0 || (size_t)n > sizeof(frame)) break;
        if (frame[0] != 2 && frame[0] != 3 && frame[0] != 4 && frame[0] != 5) continue;
        limit_command_window(frame, (size_t)n);
        if (!send_frame(link_state.bridge, frame, (size_t)n, false)) break;
    }
    signal_stop();
    return NULL;
}

static void release_fd(int *fd) {
    if (*fd >= 0) close(*fd);
    *fd = -1;
}

bool ax210_transport_ready(void) {
    return link_state.inbound_started && link_state.outbound_started;
}

void ax210_transport_close(void) {
    signal_stop();
    if (link_state.inbound_started) pthread_join(link_state.inbound, NULL);
    if (link_state.outbound_started) pthread_join(link_state.outbound, NULL);
    link_state.inbound_started = link_state.outbound_started = false;
    release_fd(&link_state.host);
    release_fd(&link_state.bridge);
    release_fd(&link_state.hci);
    release_fd(&link_state.stop);
}

int ax210_transport_open(void) {
    if (ax210_transport_ready()) return link_state.host;
    link_state.hci = open_controller();
    if (link_state.hci < 0) return -1;
    int pair[2];
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, pair) < 0) goto fail;
    link_state.host = pair[0];
    link_state.bridge = pair[1];
    link_state.stop = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    if (link_state.stop < 0) goto fail;
    if (pthread_create(&link_state.outbound, NULL, host_to_controller, NULL) != 0) goto fail;
    link_state.outbound_started = true;
    if (pthread_create(&link_state.inbound, NULL, controller_to_host, NULL) != 0) goto fail;
    link_state.inbound_started = true;
    return link_state.host;
fail:
    ERROR("Could not start H4 transport");
    ax210_transport_close();
    return -1;
}

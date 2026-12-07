#include <stddef.h>
#include <hardware_legacy/wifi_hal.h>
#include <net/if.h>
#include <pthread.h>
#include <string.h>
#include <unistd.h>
#include "country.h"

namespace {
constexpr char kWlan[] = "wlan0";
pthread_mutex_t state_lock = PTHREAD_MUTEX_INITIALIZER;
pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
bool stopping = true;
int radio_token;
int station_token;
const wifi_handle radio = reinterpret_cast<wifi_handle>(&radio_token);
wifi_interface_handle interfaces[] = {reinterpret_cast<wifi_interface_handle>(&station_token)};

wifi_error ready() {
    char target[256];
    const ssize_t n = readlink("/sys/class/net/wlan0/device/driver", target, sizeof(target) - 1);
    if (n <= 0 || if_nametoindex(kWlan) == 0) return WIFI_ERROR_NOT_AVAILABLE;
    target[n] = 0;
    const char* name = strrchr(target, '/');
    return name && strcmp(name + 1, "iwlwifi") == 0 ? WIFI_SUCCESS : WIFI_ERROR_NOT_AVAILABLE;
}
wifi_error initialize(wifi_handle* out) {
    if (!out) return WIFI_ERROR_INVALID_ARGS;
    if (ready() != WIFI_SUCCESS) return WIFI_ERROR_NOT_AVAILABLE;
    pthread_mutex_lock(&state_lock);
    stopping = false;
    *out = radio;
    pthread_mutex_unlock(&state_lock);
    return WIFI_SUCCESS;
}
void event_loop(wifi_handle handle) {
    if (handle != radio) return;
    pthread_mutex_lock(&state_lock);
    while (!stopping) pthread_cond_wait(&changed, &state_lock);
    pthread_mutex_unlock(&state_lock);
}
void cleanup(wifi_handle handle, wifi_cleaned_up_handler done) {
    if (handle != radio) return;
    pthread_mutex_lock(&state_lock);
    stopping = true;
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&state_lock);
    if (done) done(handle);
}
wifi_error get_interfaces(wifi_handle handle, int* count, wifi_interface_handle** out) {
    if (handle != radio || !count || !out) return WIFI_ERROR_INVALID_ARGS;
    if (ready() != WIFI_SUCCESS) return WIFI_ERROR_NOT_AVAILABLE;
    *count = 1;
    *out = interfaces;
    return WIFI_SUCCESS;
}
wifi_error interface_name(wifi_interface_handle iface, char* out, size_t len) {
    if (iface != interfaces[0] || !out || len < sizeof(kWlan)) return WIFI_ERROR_INVALID_ARGS;
    memcpy(out, kWlan, sizeof(kWlan));
    return WIFI_SUCCESS;
}
wifi_error features(wifi_interface_handle iface, feature_set* out) {
    if (iface != interfaces[0] || !out) return WIFI_ERROR_INVALID_ARGS;
    *out = WIFI_FEATURE_INFRA | WIFI_FEATURE_INFRA_5G;
    return WIFI_SUCCESS;
}
#ifdef AGICE_COUNTRY_CALLBACK
wifi_error set_country(wifi_interface_handle iface, const char* code) {
    if (iface != interfaces[0]) return WIFI_ERROR_INVALID_ARGS;
    if (ready() != WIFI_SUCCESS) return WIFI_ERROR_NOT_AVAILABLE;
    return ax210_set_country(kWlan, code);
}
#endif
}  // namespace

// wificond and wpa_supplicant perform scanning and association over nl80211.
// Android initializes the remaining callbacks to its standard unsupported handlers.
extern "C" wifi_error init_wifi_vendor_hal_func_table(wifi_hal_fn* table) {
    if (!table) return WIFI_ERROR_INVALID_ARGS;
    table->wifi_initialize = initialize;
    table->wifi_wait_for_driver_ready = ready;
    table->wifi_event_loop = event_loop;
    table->wifi_cleanup = cleanup;
    table->wifi_get_ifaces = get_interfaces;
    table->wifi_get_iface_name = interface_name;
    table->wifi_get_supported_feature_set = features;
#ifdef AGICE_COUNTRY_CALLBACK
    table->wifi_set_country_code = set_country;
#endif
    return WIFI_SUCCESS;
}

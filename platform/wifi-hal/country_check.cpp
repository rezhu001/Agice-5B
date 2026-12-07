// Test a staged library directly, without replacing the running Android HAL.
#include <stddef.h>
#include <hardware_legacy/wifi_hal.h>
#include <dlfcn.h>
#include <stdio.h>

int main(int argc, char** argv) {
    if (argc != 3) {
        fprintf(stderr, "Usage: country-check /absolute/path/to/librkwifi-ctrl.so CC\n");
        return 2;
    }
    void* lib = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!lib) { fprintf(stderr, "%s\n", dlerror()); return 2; }
    using Init = wifi_error (*)(wifi_hal_fn*);
    auto init = reinterpret_cast<Init>(dlsym(lib, "init_wifi_vendor_hal_func_table"));
    wifi_hal_fn fn{};
    if (!init || init(&fn) != WIFI_SUCCESS || !fn.wifi_initialize ||
        !fn.wifi_get_ifaces || !fn.wifi_cleanup || !fn.wifi_set_country_code) {
        fprintf(stderr, "Missing HAL callbacks\n");
        return 2;
    }
    wifi_handle h{};
    if (fn.wifi_initialize(&h) != WIFI_SUCCESS) {
        fprintf(stderr, "AX210 wlan0 unavailable\n");
        return 2;
    }
    int n = 0;
    wifi_interface_handle* ifaces = nullptr;
    wifi_error rc = fn.wifi_get_ifaces(h, &n, &ifaces);
    if (rc == WIFI_SUCCESS)
        rc = (n == 1 && ifaces) ? fn.wifi_set_country_code(ifaces[0], argv[2])
                               : WIFI_ERROR_NOT_AVAILABLE;
    printf("wifi_set_country_code=%d (see logcat -s Rock5BCountry)\n", int(rc));
    fn.wifi_cleanup(h, nullptr);
    dlclose(lib);
    return rc == WIFI_SUCCESS ? 0 : 1;
}

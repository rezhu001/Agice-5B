#pragma once
#include <stddef.h>
#include <hardware_legacy/wifi_hal.h>

// HIDL converts its two country bytes to a nul-terminated legacy HAL string.
wifi_error ax210_set_country(const char* iface, const char* code);

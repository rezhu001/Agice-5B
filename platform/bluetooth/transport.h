#pragma once

#include <stdbool.h>

int ax210_power(bool on);
int ax210_transport_open(void);
bool ax210_transport_ready(void);
void ax210_transport_close(void);

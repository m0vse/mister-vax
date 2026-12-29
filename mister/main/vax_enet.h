#pragma once

#include <stddef.h>

void vax_enet_menu(char *config, size_t capacity);
void vax_enet_start();
void vax_enet_stop();
void vax_enet_poll();

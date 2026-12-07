#include "bt_vendor_lib.h"
#include "transport.h"

#include <pthread.h>
#include <stddef.h>

static pthread_mutex_t lifecycle = PTHREAD_MUTEX_INITIALIZER;
static const bt_vendor_callbacks_t *callbacks;

static int vendor_init(const bt_vendor_callbacks_t *table, unsigned char *address) {
    (void)address; /* The USB controller supplies its own public address. */
    if (!table || table->size < offsetof(bt_vendor_callbacks_t, epilog_cb) + sizeof(table->epilog_cb))
        return -1;
    pthread_mutex_lock(&lifecycle);
    callbacks = table;
    pthread_mutex_unlock(&lifecycle);
    return 0;
}

static int vendor_op(bt_vendor_opcode_t op, void *arg) {
    cfg_result_cb notify = NULL;
    cfg_a2dp_cb offload = NULL;
    uint8_t audio_handle = 0;
    bt_vendor_op_result_t result = BT_VND_OP_RESULT_SUCCESS;
    int ret = 0;

    pthread_mutex_lock(&lifecycle);
    if (!callbacks) {
        pthread_mutex_unlock(&lifecycle);
        return -1;
    }
    switch (op) {
    case BT_VND_OP_POWER_CTRL:
        ret = arg ? ax210_power(*(int *)arg == BT_VND_PWR_ON) : -1;
        break;
    case BT_VND_OP_USERIAL_OPEN: {
        int fd = arg ? ax210_transport_open() : -1;
        if (fd >= 0) {
            for (int i = 0; i < CH_MAX; ++i) ((int *)arg)[i] = fd;
        }
        ret = fd >= 0 ? 1 : 0;
        break;
    }
    case BT_VND_OP_USERIAL_CLOSE:
        ax210_transport_close();
        break;
    case BT_VND_OP_FW_CFG:
        /* btintel has uploaded the firmware by the time the version check succeeds. */
        result = ax210_transport_ready() ? BT_VND_OP_RESULT_SUCCESS : BT_VND_OP_RESULT_FAIL;
        notify = callbacks->fwcfg_cb;
        break;
    case BT_VND_OP_SCO_CFG:
        notify = callbacks->scocfg_cb;
        break;
    case BT_VND_OP_SET_AUDIO_STATE:
        notify = callbacks->audio_state_cb;
        break;
    case BT_VND_OP_GET_LPM_IDLE_TIMEOUT:
        if (arg) *(uint32_t *)arg = 0; /* USB runtime power management belongs to the kernel. */
        else ret = -1;
        break;
    case BT_VND_OP_LPM_SET_MODE:
        notify = callbacks->lpm_cb;
        break;
    case BT_VND_OP_LPM_WAKE_SET_STATE:
        break;
    case BT_VND_OP_EPILOG:
        notify = callbacks->epilog_cb;
        break;
    case BT_VND_OP_A2DP_OFFLOAD_START:
    case BT_VND_OP_A2DP_OFFLOAD_STOP:
        if (callbacks->size >= sizeof(*callbacks)) offload = callbacks->a2dp_offload_cb;
        if (arg) audio_handle = ((bt_vendor_op_a2dp_offload_t *)arg)->bta_av_handle;
        result = BT_VND_OP_RESULT_FAIL; /* This board uses host audio processing. */
        ret = -1;
        break;
    default:
        ret = -1;
        break;
    }
    pthread_mutex_unlock(&lifecycle);

    /* The stock HAL may call vendor_op again from its firmware callback. */
    if (notify) notify(result);
    if (offload) offload(result, op, audio_handle);
    return ret;
}

static void vendor_cleanup(void) {
    pthread_mutex_lock(&lifecycle);
    ax210_transport_close();
    callbacks = NULL;
    pthread_mutex_unlock(&lifecycle);
}

__attribute__((visibility("default")))
const bt_vendor_interface_t BLUETOOTH_VENDOR_LIB_INTERFACE = {
    .size = sizeof(bt_vendor_interface_t),
    .init = vendor_init,
    .op = vendor_op,
    .cleanup = vendor_cleanup,
};

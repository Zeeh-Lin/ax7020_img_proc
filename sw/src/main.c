#include "display_demo.h"
#include "display_ctrl/display_ctrl.h"
#include "sleep.h"
#include "xgpio.h"
#include "xil_cache.h"
#include "xil_printf.h"
#include "xparameters.h"
#include "xuartps_hw.h"

#ifdef SDT
#include "bspconfig.h"
#define VDMA_ID XPAR_XAXIVDMA_0_BASEADDR
#define VTC_ID  XPAR_XVTC_0_BASEADDR
#define GPIO_ID XPAR_XGPIO_0_BASEADDR
#else
#define VDMA_ID XPAR_AXIVDMA_0_DEVICE_ID
#define VTC_ID  XPAR_VTC_0_DEVICE_ID
#define GPIO_ID XPAR_GPIO_0_DEVICE_ID
#endif

static u8 frameBuf[DISPLAY_NUM_FRAMES][DEMO_MAX_FRAME] __attribute__((aligned(64)));
static XAxiVdma vdma;
static DisplayCtrl display;
static XGpio gpio;
static unsigned mode, split, pattern;

static u32 pixel(int x, int y)
{
    static const u32 bars[] = {
        0xffffff, 0xff0000, 0x00ff00, 0x0000ff,
        0xffff00, 0x00ffff, 0xff00ff, 0x000000
    };
    switch (pattern) {
    case DEMO_PATTERN_1:
        return ((x ^ y) & 32) ? 0xffffff : 0;
    case DEMO_PATTERN_2:
        return (x * 255 / 799) * 0x010101;
    case DEMO_PATTERN_3:
        return bars[x / 100];
    }

    if (y < 300) {
        int h = x * 60 / 799;
        int v = y * 60 / 299;
        return ((75 + h) << 16) | ((75 + v) << 8) | (75 + (h + v) / 2);
    }
    if (y >= 500)
        return bars[x / 100];
    if (x >= 600)
        return (x & 2) ? 0xffffff : 0;

    // Nested rectangles on the left and a diagonal cross in the center.
    int dy = y - 300;
    if (x < 300) {
        int dx = x < 150 ? x : 299 - x;
        dy = dy < 100 ? dy : 199 - dy;
        return ((dx < dy ? dx : dy) / 12 & 1) ? 0xffffff : 0;
    }
    int d = (x - 300) * 2 / 3;
    return ((d - dy >= -3 && d - dy <= 3) ||
            (d + dy >= 196 && d + dy <= 202)) ? 0xffffff : 0;
}

static void redraw(void)
{
    for (int y = 0; y < 600; ++y) {
        u8 *p = frameBuf[0] + y * DEMO_STRIDE;
        for (int x = 0; x < 800; ++x, p += BYTES_PIXEL) {
            u32 rgb = pixel(x, y);
            p[0] = rgb;
            p[1] = rgb >> 8;
            p[2] = rgb >> 16;
        }
    }
    Xil_DCacheFlushRange((UINTPTR)frameBuf[0], 600 * DEMO_STRIDE);
}

static void menu(void)
{
    xil_printf("DDR framebuffer 0x%08x, 800x600 BGR, stride %d\r\n",
               (unsigned)(UINTPTR)frameBuf[0], DEMO_STRIDE);
    xil_printf("0 bypass  1 grayscale  2 HistEqu  3 Sobel  s split  p pattern  h/? help\r\n"
               "Patterns: 0 composite  1 checkerboard  2 ramp  3 bars\r\n"
               "Keys: 0 mode  1 split  2 pattern\r\n");
}

static void update(void)
{
    XGpio_DiscreteWrite(&gpio, 1, 8 | (split << 2) | mode);
    xil_printf("mode=%d split=%d pattern=%d\r\n", mode, split, pattern);
}

int main(void)
{
    u8 *frames[DISPLAY_NUM_FRAMES] = {frameBuf[0]};
    XAxiVdma_Config *cfg = XAxiVdma_LookupConfig(VDMA_ID);
    if (!cfg || XAxiVdma_CfgInitialize(&vdma, cfg, cfg->BaseAddress) != XST_SUCCESS) {
        xil_printf("VDMA initialization failed\r\n");
        return 1;
    }
    if (XGpio_Initialize(&gpio, GPIO_ID) != XST_SUCCESS) {
        xil_printf("GPIO initialization failed\r\n");
        return 1;
    }
    XGpio_SetDataDirection(&gpio, 1, 0);
    XGpio_SetDataDirection(&gpio, 2, 0xf);
    XGpio_DiscreteWrite(&gpio, 1, 0);
    redraw();
    if (DisplayInitialize(&display, &vdma, VTC_ID, XPAR_AXI_DYNCLK_0_BASEADDR,
                          frames, DEMO_STRIDE) != XST_SUCCESS ||
        DisplayStart(&display) != XST_SUCCESS) {
        xil_printf("Display startup failed\r\n");
        return 1;
    }
    menu();
    update();
    unsigned previous = XGpio_DiscreteRead(&gpio, 2) & 7;
    for (;;) {
        unsigned keys = XGpio_DiscreteRead(&gpio, 2) & 7;
        unsigned pressed = 0;
        if (keys != previous) {
            usleep(20000);
            if (keys == (XGpio_DiscreteRead(&gpio, 2) & 7)) {
                pressed = previous & ~keys;
                previous = keys;
            }
        }
        int c = -1;
        if (XUartPs_IsReceiveData(STDOUT_BASEADDRESS))
            c = XUartPs_ReadReg(STDOUT_BASEADDRESS, XUARTPS_FIFO_OFFSET) & 0xff;
        if (c >= '0' && c <= '3')
            mode = c - '0';
        else if (c == 's' || c == 'S')
            pressed |= 2;
        else if (c == 'p' || c == 'P')
            pressed |= 4;
        else if (c == 'h' || c == 'H' || c == '?') {
            menu();
            if (!pressed)
                continue;
        } else if (!pressed)
            continue;

        if (pressed & 1)
            mode = (mode + 1) & 3;
        if (pressed & 2)
            split ^= 1;
        if (pressed & 4) {
            pattern = (pattern + 1) & 3;
            redraw();
        }
        update();
    }
}

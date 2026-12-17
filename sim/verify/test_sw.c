#include <stdio.h>
#include <math.h>
#include <setjmp.h>
#if defined(_MSC_VER) && !defined(__clang__)
// Host stubs never DMA from the frame buffer, so GCC alignment is unnecessary.
#define __attribute__(x)
#endif
#define main firmware_main
#include "main.c"
#undef main

XVtc_Config config;
XVtc_Timing timing;
XAxiVdma_DmaSetup dma;
static jmp_buf escape;
static int stuck, reads, running, failure, writes, cursor;
static unsigned last;
static void check(int ok,const char *name) {
    printf("[%s] %s\n",ok?"PASS":"BUG",name);
}
int self_test(void) { return failure; }
void record_write(unsigned v) { last=v; writes++; }
int next_char(void) {
    if(cursor==4) longjmp(escape,1);
    return "2sh?"[cursor++];
}
void Xil_Out32(u32 addr,u32 v) {
    if(addr==OFST_DYNCLK_CTRL && !stuck) running=v&1;
}
u32 Xil_In32(u32 addr) {
    (void)addr;
    if(stuck && ++reads>10000) longjmp(escape,1);
    return running;
}
static int dma_stuck, busy_reads;
int vdma_busy_poll(void) {
    if (!dma_stuck) return 0;
    if (++busy_reads > 10000) longjmp(escape, 1);
    return 1;
}

static void dma_poll_test(void) {
    DisplayCtrl probe = display;
    dma_stuck = 1;
    busy_reads = 0;
    if (!setjmp(escape)) DisplayStop(&probe);
    dma_stuck = 0;
    check(busy_reads <= 10000, "DisplayStop must return within 10000 busy polls");
}

static void poll_test(int stop) {
    running=stop;
    stuck=1;
    reads=0;
    if(!setjmp(escape)) {
        if(stop) ClkStop(0);
        else ClkStart(0);
    }
    check(reads<=10000,stop?"M8 ClkStop must return within 10000 reads":"M8 ClkStart must return within 10000 reads");
    stuck=0;
}
static void clock_test(double target) {
    ClkMode c={0};
    ClkConfig regs;
    ClkFindParams(target,&c);
    int valid=c.fbmult && c.fbmult<=sizeof lock_lookup/sizeof *lock_lookup &&
        c.fbmult<=sizeof filter_lookup_low/sizeof *filter_lookup_low;
    u32 divs[]={c.fbmult,c.maindiv,c.clkdiv};
    for(int i=0;i<3;i++)
        valid &= ClkDivider(divs[i])!=ERR_CLKDIVIDER && ClkCountCalc(divs[i])!=ERR_CLKCOUNTCALC;
    double err=fabs(c.freq-target)/target;
    printf("[%s] %.2f MHz actual %.5f error %.3f%% fbmult=%u\n",
        valid && ClkFindReg(&regs,&c) && err<0.005?"PASS":"BUG",target,c.freq,100*err,c.fbmult);
}
int main(void) {
    double targets[]={VMODE_800x600.freq,VMODE_640x480.freq,VMODE_1280x720.freq,
                      VMODE_1920x1080.freq,10,200};
    for(int i=0;i<6;i++) clock_test(targets[i]);
    poll_test(0);
    poll_test(1);
    int good=DEMO_STRIDE==5760 && BYTES_PIXEL==3 && sizeof frameBuf[0]>=600*5760;
    for(pattern=0;good && pattern<4;pattern++) {
        redraw();
        for(int y=0;y<600;y++) for(int x=0;x<800;x++) {
            u8 *b=frameBuf[0]+5760*y+3*x;
            good &= x/100<8 && pixel(x,y)==(u32)(b[0]|b[1]<<8|b[2]<<16);
        }
    }
    check(good,"H4 four patterns BGR little-endian RGB888");
    pattern=0;
    if(!setjmp(escape)) {
        firmware_main();
        return 2;
    }
    check(last==14 && mode==2 && split==1,"UART mode/split GPIO");
    printf("[%s] GPIO writes including h/?=%d expected=4\n", writes==4?"PASS":"WARN", writes);
    check(timing.HActiveVideo==800 && timing.HFrontPorch==40 && timing.HSyncWidth==128 &&
          timing.HBackPorch==88 && timing.VActiveVideo==600 && timing.V0FrontPorch==1 &&
          timing.V0SyncWidth==4 && timing.V0BackPorch==23 && timing.HSyncPolarity &&
          timing.VSyncPolarity && !timing.Interlaced,"VTC 800x600");
    check(dma.HoriSizeInput==2400 && dma.VertSizeInput==600 && dma.Stride==5760,"VDMA geometry");
    dma_poll_test();
    check(DisplayStop(&display)==0,"DisplayStop");
    failure=XST_FAILURE;
    check(DisplayStart(&display)!=0,"M9 propagate VTC self-test failure");
    check(DisplayChangeFrame(&display,1)!=0 && display.curFrame==0,"reject frame index 1");
    check(DisplayStop(&display)==XST_SUCCESS,"DisplayStop already stopped");
    check(DisplaySetMode(&display,&VMODE_640x480)==XST_SUCCESS &&
          display.vMode.width==640 && display.vMode.height==480 &&
          DisplaySetMode(&display,&VMODE_800x600)==XST_SUCCESS,"DisplaySetMode update and restore");
    failure=XST_SUCCESS;
    check(DisplayStart(&display)==XST_SUCCESS && display.state==DISPLAY_RUNNING &&
          DisplayStart(&display)==XST_SUCCESS,"DisplayStart already running");
    return 0;
}

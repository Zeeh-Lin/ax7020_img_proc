#pragma once
#include <stdint.h>
typedef uint8_t u8;
typedef uint32_t u32;
typedef uint64_t u64;
typedef uintptr_t UINTPTR;
typedef int XAxiVdma, XVtc, XGpio;
typedef struct {u32 BaseAddress;} XAxiVdma_Config, XVtc_Config;
typedef struct {
    u32 HoriSizeInput, VertSizeInput, Stride, FixedFrameStoreAddr, FrameDelay,
        EnableCircularBuf, EnableSync, PointNum, EnableFrameCounter, FrameStoreStartAddr[1];
} XAxiVdma_DmaSetup;
typedef struct {
    int HActiveVideo,HFrontPorch,HSyncWidth,HBackPorch,HSyncPolarity,VActiveVideo,
        V0FrontPorch,V0SyncWidth,V0BackPorch,V1FrontPorch,V1SyncWidth,V1BackPorch,
        VSyncPolarity,Interlaced;
} XVtc_Timing;
typedef struct {
    int VBlankPolSrc,VSyncPolSrc,HBlankPolSrc,HSyncPolSrc,ActiveVideoPolSrc,
        ActiveChromaPolSrc,VChromaSrc,VActiveSrc,VBackPorchSrc,VSyncSrc,
        VFrontPorchSrc,VTotalSrc,HActiveSrc,HBackPorchSrc,HSyncSrc,HFrontPorchSrc,HTotalSrc;
} XVtc_SourceSelect;

#define XST_SUCCESS 0
#define XST_FAILURE 1
#define XST_DMA_ERROR 2
#define XPAR_AXI_DYNCLK_0_BASEADDR 0
#define xdbg_printf(...) ((void)0)
#define xil_printf(...) ((void)0)
#define usleep(...) ((void)0)
#define Xil_DCacheFlushRange(...) ((void)0)
#define XGpio_Initialize(...) 0
#define XGpio_SetDataDirection(...) ((void)0)
#define XGpio_DiscreteRead(...) 7
#define XGpio_DiscreteWrite(g,c,v) ((void)(g), record_write(v))
#define XUartPs_IsReceiveData(...) 1
#define XUartPs_ReadReg(...) next_char()
void record_write(unsigned);
int next_char(void);
void Xil_Out32(u32,u32);
u32 Xil_In32(u32);
extern XVtc_Config config;
extern XVtc_Timing timing;
extern XAxiVdma_DmaSetup dma;
int self_test(void);
#define XAxiVdma_LookupConfig(...) (&config)
#define XAxiVdma_CfgInitialize(...) 0
#define XAxiVdma_DmaStop(...) ((void)0)
int vdma_busy_poll(void);
#define XAxiVdma_IsBusy(...) vdma_busy_poll()
#define XAxiVdma_GetDmaChannelErrors(...) 0
#define XAxiVdma_ClearDmaChannelErrors(...) ((void)0)
#define XAxiVdma_DmaConfig(a,b,c) (dma=*(c),0)
#define XAxiVdma_DmaSetBufferAddr(...) 0
#define XAxiVdma_DmaStart(...) 0
#define XAxiVdma_StartParking(...) 0
#define XVtc_DisableGenerator(...) ((void)0)
#define XVtc_SelfTest(...) self_test()
#define XVtc_RegUpdateEnable(...) ((void)0)
#define XVtc_SetGeneratorTiming(a,b) (timing=*(b))
#define XVtc_SetSource(a,b) ((void)(b))
#define XVtc_EnableGenerator(...) ((void)0)
#define XVtc_LookupConfig(id) ((void)(id),&config)
#define XVtc_CfgInitialize(...) 0
#include <string.h>
#define XPAR_VTC_0_DEVICE_ID 0

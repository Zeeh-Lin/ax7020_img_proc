# AX7020 图像处理系统本地验证问题记录

## 1. 概述与验证基线

**当前复现步骤**。按[快速开始](../README.md#快速开始)完成硬件与固件构建后，在仓库根目录运行以下命令。它执行 xsim 功能测试、压力测试和已有硬件构建产物审计，不重跑布局布线。

```text
uv run ax7020 verify --strict
```

**迁移前的历史基线**。2026-12-17 的本地验证覆盖 Verilator 5.020、Vivado xsim 2026.2、GCC 主机桩和硬件构建产物审计。下文的双仿真器结果、主机测试、日志路径及统计均来自当时的流程。当前 CLI 不运行 Verilator 或 GCC 主机桩，检查总数不能直接比较。

| 基线 | 检查记录 | 按根因归类 |
|---|---|---|
| 整改前 `afef70b` | 72 PASS / 24 BUG / 28 WARN | 9 项确诊缺陷（含从 WARN 转入的注释错误），14 项告警 |
| 整改后 `a0ee297` + 同步了 VFP 冲刷和全范围参考值的本地 `sim/verify/` | **115 PASS / 0 BUG / 9 WARN** | 9 项缺陷全部修复，10 项告警闭环，保留 4 项 |

检查记录包含双仿真器重复观测。整改后 `--strict` 退出码为 0，Vivado 2026.2 和 Vitis 2026.2 全量重建均通过。

| 原始路径 | 内容 |
|---|---|
| `build/verify/report.txt`、`build/verify/lint.log` | 汇总及 GCC 测试输出、严格 lint 明细 |
| `build/verify/input.hex`、`build/verify/test_sw` | 输入激励、主机测试程序 |
| `build/verify/verilator/*.log`、`build/verify/xsim/*.log` | 两端均有 `tb_functional.log`、`tb_stress.log`，另有同名 `.build` 编译记录 |
| `build/verify/{verilator,xsim}/frame_*.hex` | 每端启动帧 start 和帧 0–16，Verilator 编译目录为 `tb_*.obj/` |
| `build/verify/xsim/` | `xvlog.log`、`xelab.log`、`xsim.log`、`xsim_*.backup.log`、`*.jou`、`*.pb`、`xsim.dir/{tb_functional,tb_stress}/xsim{kernel,crash}.log` |
| `build/vivado/reports/timing_summary.rpt` | 布线后时序，简称 T |
| `build/vivado/vivado.log`、`build/vivado/ax7020_img_proc/ax7020_img_proc.runs/impl_1/design_1_wrapper_methodology_drc_routed.rpt` | 实现日志和方法学报告，后者简称 M |

## 2. 确诊生产缺陷总览 [BUG]

源文件按目录简写。顶层在 `rtl/`，算法在 `rtl/third_party/`，固件在 `sw/src/{dynclk,display_ctrl}/`，DVI 文件在 `ip/rgb2dvi_v1_3/src/`。

| ID | 严重度 | 模块与问题 | 原位置 | 状态 | 整改后证据 |
|---|---|---|---|---|---|
| BUG-01 | High | Sobel 窗口水平错切 | `isp_utils.v:105-137` | **已修复** | 三排脉冲偏移均为零 |
| BUG-02 | High | rgb2dvi 串行时钟约束无效 | `rgb2dvi_clocks.xdc:2` | **已修复** | 生成时钟违规清零 |
| BUG-03 | High | 固件三处轮询无超时 | `dynclk.c:225,233`、`display_ctrl.c:108` | **已修复** | 三种卡死测试通过 |
| BUG-04 | Medium | Sobel 接缝垂直错位 | `img_proc_top.v:69-100` | **已修复** | 帧 14 接缝 dy=0 |
| BUG-05 | Medium | Sobel 跨帧和行首污染 | `vip_sobel.v:51-78` | **已修复** | 帧 13 前三行无残留 |
| BUG-06 | Medium | HistEqu 正反变换范围不一致 | `vip_yuv2rgb.v:55-88` | **已修复** | 256 级灰阶最大误差为 0 |
| BUG-07 | Medium | VTC 自检失败未上报 | `display_ctrl.c:230-238` | **已修复** | M9 故障注入通过 |
| BUG-08 | Medium | 换帧索引未校验 | `display_ctrl.c:445-464` | **已修复** | 拒绝索引 1 |
| BUG-09 | Low | DVI 通道注释错误 | `rgb2dvi.vhd:183-186` | **已修复** | RGB 注释与通道检查通过 |

## 3. 确诊生产缺陷详情

现象、根因、影响及行号均对应整改前快照（R 为旧版 report.txt 行号）。整改结果对应第 1 节的新基线。

### BUG-01 · Sobel 3×3 核水平错切

- **现象与实测数据**　帧 1 有 139 个像素与参考值不同，两端脉冲上、中、下排 (dx,dy) 均为 `[(-1.0, 1), (0.0, 1), (0.0, 1)]`（R6–7、33–34）。
- **代码位置与根因**　`isp_utils.v:28-42,105-137` 的 simple_dp_ram 同步读占 1 拍，加上 W−1 深度，每级延迟 W 个有效像素。shift_register 入口 in_r 又占 1 拍。`vip_sobel.v:51-78` 直接采样 in_data、tap0x、tap1x，延迟分别为 0、W+1、2W+1，当前行超前两条缓存行 1 像素。
- **影响范围**　全屏和分屏的边缘形状、梯度均可能失真。
- **复现方式**　检查帧 1 单脉冲三排响应的横向中心。
- **整改结果**　移除 `shift_register` 入口的 `in_r`，对齐 `vip_sobel` 输出级。双仿真器测得三排 (dx,dy) 均为 `[(0.0, 0), (0.0, 0), (0.0, 0)]`。

### BUG-02 · SerialClk 生成时钟无效

- **现象与实测数据**　T:68,117 两处列出同一项 `checking generated_clocks (1)`。M:30,34 有 TIMING-36 Critical Warning 和 TIMING-30 各 1 项。`vivado.log:878` 起共 12 次 [Timing 38-249]（R124–127）。T:163–166 的像素/串行时钟为 100/500 MHz，固件请求为 40/200 MHz。
- **代码位置与根因**　`rgb2dvi_clocks.xdc:2` 从 PixelClk 派生 5 倍 SerialClk。但 `scripts/pl_config.tcl:48,137-138` 禁用内部生成，`ip/axi_dynclk_v1_0/src/axi_dynclk.vhd:198-214` 由同源并行 BUFIO 和 BUFR 五分频支路供钟，PixelClk 边沿无法沿该路径传播到 SerialClk。固件模式见 `display_ctrl.c:332-334`、`vga_modes.h:67`。
- **影响范围**　串行接口时序签核依据不足。请求值也未经板上测频。
- **复现方式**　对照 T 的时钟树、M 的违规项及实现日志，按 SerialClk 过滤 38-249。
- **整改结果**　在 `rgb2dvi_clocks.xdc` 停用无效的 `PixelClk → SerialClk` 派生约束。重建后 `checking generated_clocks`、`Timing 38-249`、`TIMING-36`、`TIMING-30` 均为 0。

### BUG-03 · 三处无限轮询

- **现象与实测数据**　启动、停止和 DMA 停机分别超过 10,000 次状态读取仍未返回（R104–105、111）。
- **代码位置与根因**　`dynclk.c:222-233` 的 ClkStart/ClkStop 等待 RUNNING 置位/清零，`display_ctrl.c:108` 的 DisplayStop 等待 XAxiVdma_IsBusy 清零，均无截止条件。
- **影响范围**　时钟或 DMA 异常会阻塞启动、停机及后续交互。
- **复现方式**　主机桩分别固定 RUNNING 为 0、1，固定读通道 busy 为 1。
- **整改结果**　`ClkStart`、`ClkStop`、`DisplayStop` 最多轮询 10,000 次，超时返回错误。三种卡死注入均通过。

### BUG-04 · Sobel 分屏接缝向下偏移

- **现象与实测数据**　帧 14 差异 123 个像素，x=33 的边缘落在 rows=[24, 26]，预期 [23, 25]，dy=+1（R23–24、63–64）。
- **代码位置与根因**　`vip_sobel.v:51-78,97-100` 的窗口中心位于上一行，`img_proc_top.v:69-100` 只对齐流水拍数，原图和同步信号未补偿中心行。
- **影响范围**　水平轮廓在左右分屏交界处断开。
- **复现方式**　输入 y=24 水平线，开启 Sobel 分屏并扫描 x=33。
- **整改结果**　`img_proc_top` 测量行周期，缓存一行 RGB，抑制 Sobel 第 0 行，在 VFP 冲刷末行并将 VSYNC 延迟一行。模式 0/1/2 仍精确延迟 10 拍。双仿真器帧 14 在 x=33 处测得 `rows=[23, 25]`、`dy=[0]`，与参考图差异为 0。

### BUG-05 · 跨帧残留与行首污染

- **现象与实测数据**　帧 12、13 分别差异 194、129 像素。后帧黑底出现 129 个伪白点，rows 0,1,2=[64, 64, 1]，(0,2)=0xFFFFFF（R20–22、58–61）。
- **代码位置与根因**　`isp_utils.v:95-137` 的行缓存无复位或 VSYNC 清零。`vip_sobel.v:51-78` 仅行缓存受 in_href 门控，窗口寄存器在消隐期仍移位。
- **影响范围**　新帧顶部和行首会出现历史边缘。
- **复现方式**　帧 12 条纹后紧接纯黑帧，统计前三行非黑点。
- **整改结果**　`shift_register` 在 `!rst_n` 或 `frame_rst` 时复位，`vip_sobel` 边界补零，仅在有效区移动窗口。两端帧 13 前三行残留为 `[0, 0, 0]`，xsim 启动 X/Z 为 0。

### BUG-06 · 亮度编码范围不一致

- **现象与实测数据**　灰阶最大误差 20，Y=16 → 0x000000，Y=235 → 0xFEFFFE，0xFF4000 → 0xFF3A00（R69）。
- **代码位置与根因**　`isp_csc.v:36,72-74,116` 用全范围 0..255，`vip_yuv2rgb.v:55-88` 按有限范围 1.164(Y−16) 逆变换，链路见 `img_proc_top.v:39-51`。
- **影响范围**　均衡后暗部、高光被裁剪，彩色像素可能偏色。
- **复现方式**　检查功能测试后的灰阶扫描及橙色样本往返结果。
- **整改结果**　`vip_yuv2rgb` 改用带舍入的全范围 BT.601 Q9 逆变换。256 级灰阶最大误差为 0，Y=16/235 输出 `0x101010/0xebebeb`。橙色 `0xff4000 → 0xfe4100`，因 `isp_csc` 右移 8 位截断，各通道误差不超过 1 LSB。

### BUG-07 · DisplayStart 忽略 VTC 自检失败

- **现象与实测数据**　M9 注入失败后未向上层传播（R113）。
- **代码位置与根因**　`display_ctrl.c:230-238` 丢弃 XVtc_SelfTest 返回值，继续配置并使能发生器。
- **影响范围**　启动可能误报成功，掩盖 VTC 故障。
- **复现方式**　令自检桩返回失败，检查 DisplayStart 返回值。
- **整改结果**　`DisplayStart` 检查 `XVtc_SelfTest` 返回值，失败时调用 `ClkStop` 回滚并报错。M9 故障注入通过。

### BUG-08 · DisplayChangeFrame 接受越界索引

- **现象与实测数据**　单帧配置接受索引 1（R114）。
- **代码位置与根因**　`display_ctrl.h:71` 定义 DISPLAY_NUM_FRAMES 为 1。`display_ctrl.c:445-464` 先写 curFrame，未检查 frameIndex < DISPLAY_NUM_FRAMES。
- **影响范围**　停止时可保存无效状态，运行时可向 VDMA 提交非法帧号。
- **复现方式**　主机桩调用 DisplayChangeFrame，传入索引 1。
- **整改结果**　`DisplayChangeFrame` 校验 `frameIndex < DISPLAY_NUM_FRAMES`，运行时仅在 parking 成功后更新 `curFrame`。索引 1 被拒绝。

### BUG-09 · RBG order 注释过时

- **现象与实测数据**　R106、120–121 验证 DDR BGR 小端经 VDMA、img_proc_top 到 RGB 通道 2/1/0，注释检查告警。
- **代码位置与根因**　`rgb2dvi.vhd:183` 写成 RBG，184–186 实际为 [23:16]=R、[15:8]=G、[7:0]=B。
- **影响范围**　维护者可能误换绿蓝通道，当前连线正确。
- **复现方式**　对照四种图案的字节序和 pDataOut 三条赋值。
- **整改结果**　`rgb2dvi.vhd:183` 将 `RBG order` 更正为 `RGB order`，注释与通道映射检查均通过。

## 4. 算法、鲁棒性限制与工程诊断 [WARN]

### 已闭环（10 项）

| 项目 | 整改后验证 |
|---|---|
| 严格 lint | Verilator `-Wall` 告警从 42 降至 0 |
| 复位释放 | 像素域 `rst_pxl_clk`（`proc_sys_reset:5.0`）同步释放检查通过 |
| 构建检查 | `scripts/build_vivado.tcl` 时序裕量和时钟检查通过 |
| 例外路径 | `constr/ax7020_img_proc.xdc` 的 CDC false-path 匹配检查通过 |
| HistEqu 超额像素 | 溢出饱和测试通过 |
| 强制 Sobel 启动 | xsim 的 X/Z 像素从 129 降至 0 |
| DE 抖动 | 双仿真器分屏线位置检查通过 |
| 多比特 CDC 偏斜 | 双仿真器模式切换测试通过 |
| VFP=0 | 双仿真器旁路末尾像素检查通过 |
| 帮助命令 | `h`/`?` 跳过冗余 `update()`，GPIO 写入实测 4 次，预期 4 次 |

原实现诊断中，DSP 异步复位 DPIR-1 从 51 降至 0，`key[*]`、`led[*]` 缺少 I/O 延迟的 TIMING-18 从 8 降至 0。剩余的 TIMING-9 见下表。

### 保留的算法/IP 固有特性（4 项，共 9 条检查记录）

| 项目 | 记录数 | 实测与原因 |
|---|---:|---|
| HistEqu 单灰度帧 | 2 | 两端帧 7 纯黑输入均有 3072 点变白，符合 `255*CDF/N` 和 `tb_stress.v` 的均匀帧基线 |
| HistEqu 切场滞后一帧 | 2 | 两端帧 10 与当前帧 CDF 相差 3070 点。单遍流式处理无整帧 BRAM 缓存，使用前帧 CDF |
| 合成短消隐 | 4 | 120 拍不足 256 拍，两端各报前帧 CDF 错 89 点、后续计数错 512 点。800×600 VESA 消隐为 29,568 拍，超过所需周期的 100 倍 |
| TIMING-9 | 1 | `report_cdc` 定位到 Xilinx `v_tc:6.2` 内部 `SYNC2PROCCLK_I`。`img_proc_0` 的 CDC 路径均为 `CDC-3 Info`（两级触发器，`ASYNC_REG`） |

## 5. 未在本地覆盖的板级实测风险

- 单帧缓存 `redraw()`（`sw/src/main.c:64-80,148`）与 VDMA 并发读写可能撕裂。连续换图并拍摄接缝。
- 物理按键抖动和异步采样可能导致漏触发或重复触发。对照 GPIO 波形统计短按、长按事件。
- 真实 MMCM 失锁与重锁恢复尚未验证。监测 LOCKED、复位释放及视频恢复时间。
- 显示器 EDID 和 HDMI 兼容性待测。记录不同屏幕冷启动、热插拔与 800×600 锁定结果。

## 6. 已验证通过的基线项 [PASS]

- Bypass、Gray 全屏和分屏均位精确，参考差异为 0。
- 800×600 同步延迟 10 拍、有效区、分屏线、消隐、VTC 和 VDMA 几何参数通过。
- 异步复位后输出恢复已知值，四种 DDR BGR 图案及 RGB 通道映射、UART 模式和分屏、正常停机、JTAG 产物检查与 PS 启动顺序通过。
- 六档动态时钟参数计算中，40、25、10、200 MHz 误差均为 0.000%，74.25 → 74.28571 MHz、148.50 → 148.57143 MHz 均为 0.048%。按报告顺序反馈倍频为 6、10、52、52、6、10。
- 迁移前的 Verilator 和 xsim 基础仿真 均报告 `PASS timing`、`PASS all five modes`。全套严格验证 **115 PASS / 0 BUG / 9 WARN**，退出码 0。
- Vivado 2026.2 全量构建通过，布线后 WNS/WHS/WPWS = **+1.324/+0.051/+0.529 ns**，已导出 `.bit` 和 `.xsa`。
- Vitis 2026.2 基于新导出的 `.xsa` 完成 `ax7020_img_proc_app.elf` 编译与链接。

# AX7020 FPGA 图像处理系统

## 任务要求

> 设计一个能实现基本视频/图像处理功能的数字集成电路，例如图像增强、灰度转换、边缘检测等。使用 Verilog 或 VHDL 等程序设计语言进行逻辑描述，使用 Vivado、Quartus 或其他适合的 EDA 工具进行综合和仿真验证。自选适当的 FPGA 开发板，进行上板测试。

## 硬件平台与系统方案

- **开发板**：ALINX AX7020（Zynq-7020，`xc7z020clg400-2`）
- **显示输出**：HDMI 接口电脑显示器
- **测试输入**：无摄像头、无 SD 卡；采用 **PS + PL（VDMA）** 架构，由 Zynq PS 将静态测试图像写入 DDR3 帧缓存，经 AXI VDMA 连续读出至 PL 端纯 Verilog 图像处理流水线，实时输出到 HDMI 显示器。
- **设计原则**：以胶水粘合现成成熟模块为主，最小化新增代码：
  - **硬件底座**：复用 `refs/AX7020_2023.1/course_s2_vitis/14_vdma_hdmi_out` 的 PS/DDR/VDMA/HDMI 框架与引脚约束。
  - **纯 Verilog 处理核**：复用 `refs/zynq_cam_isp_demo/xil_ip_repo/` 中的 `xil_isp_lite_1.0`（RGB→YUV/灰度）与 `xil_vip_1.0`（直方图均衡增强、3×3 Sobel 边缘检测、YUV→RGB）。

## 功能目标

支持通过板载按键或串口实时切换以下模式：

1. **原图直通（Bypass）**
2. **灰度转换**（RGB→Y）
3. **图像增强**（直方图均衡）
4. **边缘检测**（3×3 Sobel）
5. **左右分屏对比**（可开关：左侧显示原图，右侧显示当前处理结果）

## Roadmap

- [ ] **Phase 1：纯 Verilog 胶水封装与仿真验证**
  - 抽取并粘合 `isp_csc`、`vip_hist_equ`、`vip_sobel`、`vip_yuv2rgb` 等现成模块，加入模式选择与左右分屏对比（对齐原图与处理通路延迟）。
  - 构建仿真 Testbench（支持静态图片输入与处理结果图导出），使用 Verilator 与 Vivado xsim 完成功能与时序仿真验证。
- [ ] **Phase 2：AX7020 Vivado 硬件工程集成**
  - 以 Tcl 脚本方式基于 AX7020 `14_vdma_hdmi_out` 搭建工程，将图像处理 IP 串入 VDMA→HDMI 通路，完成 Vivado 2026.2 IP 升级、综合、实现并导出 `.bit` 与 `.xsa`。
- [ ] **Phase 3：Vitis 裸机驱动与上板实测**
  - 编译裸机程序将静态测试图加载至 DDR 帧缓存，实现串口/按键切换处理模式与左右分屏开关，接 HDMI 显示器完成上板实测与效果记录。

## 目录结构（规划）

```text
.
├── AGENTS.md        # 多 Agent 协作与工程规范
├── README.md        # 项目说明与 Roadmap
├── .gitignore       # Vivado/Vitis/本地环境忽略规则
├── rtl/             # 胶水 Verilog 顶层与模式/分屏封装
├── ip/              # 轻量定制 IP 源码（如需要）
├── constr/          # AX7020 引脚与时序约束 (.xdc)
├── scripts/         # Vivado / Vitis 一键构建 Tcl 与辅助脚本
├── sim/             # 仿真 Testbench 与测试图转换脚本
├── sw/              # Vitis 裸机 C 源码
├── build/           # [Ignored] Vivado/Vitis 构建产物
└── refs/            # [Ignored] 本地参考仓库
```

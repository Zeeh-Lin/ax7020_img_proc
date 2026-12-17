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

- [x] **Phase 1：纯 Verilog 封装与仿真验证**。使用 Verilator 和 Vivado xsim 检查处理结果与视频时序。
- [x] **Phase 2：Vivado 硬件集成**。已导出 bitstream 和 XSA，布线后 WNS/WHS/WPWS 分别为 +1.324/+0.051/+0.529 ns。生成时钟检查问题、TIMING-36、DPIR-1 和 TIMING-18 均为 0。
- [ ] **Phase 3：Vitis 裸机驱动与上板实测**。固件和 JTAG 脚本已就绪，待实板验收并记录结果。

## 快速开始

准备 Python 3、Verilator、Vivado/Vitis 2026.2 和 XSDB，在仓库根目录执行。上板前按[上板指南](docs/bringup.md)接线并打开串口。全量验证需要 GCC 和本地 `sim/verify/`，结果见[验证问题记录](docs/verification_issues.md)。

```bash
bash sim/run_verilator.sh
bash sim/run_xsim.sh         # 可选，交叉验证
bash scripts/build_vivado.sh
bash scripts/build_vitis.sh
bash sim/verify/run_all.sh --strict  # 上板前全量验证，含 Verilator、xsim、GCC 主机桩和硬件构建审计
bash scripts/run_jtag.sh     # 已有配套构建产物时只需这一步
```

预期 HDMI 输出为 800×600 @ 60 Hz（像素时钟 40 MHz）。串口设为 115200 8N1，发送 `h` 查看菜单。

## 目录结构

```text
.
├── rtl/             # 图像处理顶层与第三方 Verilog 模块
├── ip/              # 动态时钟、RGB2DVI 和 TMDS IP
├── constr/          # AX7020 引脚与时序约束
├── scripts/         # Vivado、Vitis 构建与 JTAG 下载脚本
├── sim/             # 仿真激励、Testbench 与结果检查
├── sw/              # 裸机程序与显示驱动
├── docs/            # 上板指南与验证问题追踪记录（bringup.md、verification_issues.md）
├── build/           # 本地构建与仿真产物（忽略）
└── refs/            # 本地参考工程（忽略）
```

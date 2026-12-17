# AX7020 FPGA 图像处理系统

## 任务要求

> 设计一个能实现基本视频/图像处理功能的数字集成电路，例如图像增强、灰度转换、边缘检测等。使用 Verilog 或 VHDL 等程序设计语言进行逻辑描述，使用 Vivado、Quartus 或其他适合的 EDA 工具进行综合和仿真验证。自选适当的 FPGA 开发板，进行上板测试。

## 硬件平台与系统方案

- **开发板**：ALINX AX7020（Zynq-7020，`xc7z020clg400-2`）
- **显示输出**：HDMI 接口电脑显示器
- **测试输入**：无摄像头、无 SD 卡；采用 **PS + PL（VDMA）** 架构，由 Zynq PS 将静态测试图像写入 DDR3 帧缓存，经 AXI VDMA 连续读出至 PL 端纯 Verilog 图像处理流水线，实时输出到 HDMI 显示器。
- **模块复用**。沿用 ALINX 的 PS/DDR/VDMA/HDMI 框架与引脚约束。所需的灰度转换、直方图均衡、Sobel 和色彩转换 Verilog 核均已收录在 `rtl/third_party/`，DynClk、RGB2DVI 和 TMDS IP 位于 `ip/`。克隆本仓库即可获得全部设计源码，无需另行下载 `refs/` 参考工程。

## 功能目标

支持通过板载按键或串口实时切换以下模式：

1. **原图直通（Bypass）**
2. **灰度转换**（RGB→Y）
3. **图像增强**（直方图均衡）
4. **边缘检测**（3×3 Sobel）
5. **左右分屏对比**（可开关：左侧显示原图，右侧显示当前处理结果）

## Roadmap

- [x] **Phase 1：纯 Verilog 封装与仿真验证**。使用 Vivado xsim 检查处理结果与视频时序。
- [x] **Phase 2：Vivado 硬件集成**。已导出 bitstream 和 XSA，布线后 WNS/WHS/WPWS 分别为 +1.324/+0.051/+0.529 ns。生成时钟检查问题、TIMING-36、DPIR-1 和 TIMING-18 均为 0。
- [ ] **Phase 3：Vitis 裸机驱动与上板实测**。固件和 JTAG 脚本已就绪，待实板验收并记录结果。

## 快速开始

安装 uv 和 AMD/Xilinx Vivado、Vitis 2026.2（含 xsim 和 XSDB）。uv 自动管理 Python 3.10 及以上版本。完整验证还需 Verilator 及其构建工具链和主机 C 编译器。

在仓库根目录按顺序执行以下命令。Linux 终端和 Windows PowerShell、CMD 使用相同命令。

```text
uv run ax7020 doctor
uv run ax7020 sim
uv run ax7020 build-vivado
uv run ax7020 build-vitis
uv run ax7020 verify --strict
```

- `doctor` 检查 Vivado、xsim、Vitis 和 XSDB 等工具。CLI 自动搜索 `PATH`、`XILINX_VIVADO`、`XILINX_VITIS`、`XILINX_HOME` 和常用安装路径（Linux 的 `/opt/xilinx/`，Windows 的 `C:\Xilinx\`、`C:\AMD\`）。若显示 `[MISSING]`，可在相应子命令后加 `--vivado-dir` 或 `--vitis-dir` 指定安装目录。手动指定的路径仅对本次调用有效。
- `sim` 默认运行 xsim 基础仿真，可用 `--simulator verilator` 或 `--simulator both` 切换，检查视频时序和五种模式的像素结果。
- `build-vivado` 执行综合、实现和时序检查，导出 bitstream 与 XSA。加 `--validate` 仅校验 Block Design，不生成后续构建所需的 XSA。
- `build-vitis` 使用 XSA 构建裸机固件，生成 `.elf` 和 `ps7_init.tcl`。
- `verify --strict` 自动探测工具，用 Verilator 和 xsim 做功能交叉比对与压力测试，并运行主机 C 固件测试、Verilator `-Wall` 严格检查、xvlog 语法检查、硬件构建产物审计和 Python CLI 单元测试。出现 `BUG` 时失败。至少需要一种仿真器，缺少可选工具或报告时标记 `[SKIP]`。加 `--require-all` 要求零跳过。详见[验证套件](docs/verification_suite.md)。

按[上板指南](docs/bringup.md)接线并打开串口。已有配套构建产物时，只需执行下载命令。

```text
uv run ax7020 jtag
```

预期 HDMI 输出为 800×600 @ 60 Hz（像素时钟 40 MHz）。串口设为 115200 8N1，发送 `h` 查看菜单。

### 单元测试与清理

- 运行 CLI 单元测试用 `uv run python -m unittest discover -s tests -v`。
- `uv run ax7020 clean` 默认删除 `build/` 下全部四类产物。可用 `--target` 指定 `sim`、`verify`、`vivado`、`vitis` 或 `all`，例如 `uv run ax7020 clean --target sim` 仅清理基础仿真产物。

## 目录结构

```text
.
├── pyproject.toml   # Python 项目配置与 CLI 入口
├── uv.lock          # uv 锁文件
├── .gitattributes   # Git 文件属性
├── rtl/             # 图像处理顶层与第三方 Verilog 模块
├── ip/              # 动态时钟、RGB2DVI 和 TMDS IP
├── constr/          # AX7020 引脚与时序约束
├── scripts/         # Vivado 与 JTAG Tcl 脚本、Vitis 构建脚本
│   └── ax7020/      # 跨平台 Python CLI
├── sim/             # 仿真激励、Testbench 与结果检查
│   └── verify/      # RTL 功能与压力测试、主机固件测试及构建审计
├── sw/              # 裸机程序与显示驱动
├── tests/           # Python 单元测试
├── docs/            # 上板指南、验证套件与问题记录
└── build/           # 本地生成的构建与仿真产物（Git 忽略）
```

验证文档包括[验证套件](docs/verification_suite.md)和[验证问题记录](docs/verification_issues.md)。

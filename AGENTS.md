# AGENTS.md

本项目使用 **ALINX AX7020 (`xc7z020clg400-2`)** 开发板复现基础 FPGA 图像处理系统（灰度转换、图像增强、边缘检测、左右分屏对比），通过 HDMI 输出至显示器验证。

## 1. 核心工程原则

1. **胶水粘合优先，严格控制新增代码**
   - 本项目为复现性质，不追求算法创新。
   - 优先复用本地参考工程（`refs/AX7020_2023.1` 与 `refs/zynq_cam_isp_demo`）及公开成熟的开源 Verilog IP/轮子。
   - 仅编写必要的胶水逻辑（接口桥接、模式切换、左右分屏、Testbench 与构建脚本），避免重复造轮子。
2. **第一性原理与客观审查**
   - 保持冷静与工程严谨，不盲从用户或其他 AI 的假设。
   - 任何架构决策、时序对齐、IP 复用与工具链兼容性判断，必须基于源码事实与实际工具运行结果，存在风险或不确定性时直接指出。
3. **硬件与环境约束**
   - 目标板卡：ALINX AX7020（Zynq-7020 `xc7z020clg400-2`）。
   - 系统路线：**PS + PL（方案 A）**，基于 `refs/AX7020_2023.1/course_s2_vitis/14_vdma_hdmi_out`（PS DDR → AXI VDMA → PL 图像处理流水线 → HDMI 输出）。
   - 测试输入：**无摄像头、无 SD 卡**。静态测试图通过裸机固件数组写入 DDR 帧缓存（并可按需支持 JTAG/XSDB `dow -data` 覆写 DDR 换图）。
   - 工具链：本机安装有 Vivado 2026.2 与 Vitis 2026（位于 `/opt/xilinx/`，Vivado 环境见本地 `.envrc`）；仿真优先结合 Verilator 与 Vivado xsim。

## 2. 多 Agent 协作规范（强制使用 `codex-worker`）

- **协作模式**：严格采用 **Architect + Worker + Reviewer** 分工，激活并遵循 `codex-worker` skill：
  - **主控 Agent（Gemini / Antigravity）**：负责需求拆解、架构设计、编写契约式任务单（`.codex-tasks/<task-id>-spec.md`）、独立代码审查（审 `.patch`）、独立运行验证测试与最终提交。**禁止直接用编辑工具修改业务源码**。
  - **执行 Agent（Codex CLI）**：在沙盒中根据 spec 完成具体编码、脚本编写或受限调研。
- **Codex 模型与 Token 控制**：
  - 默认强制使用 **`--model gpt-6.3-astra --reasoning-effort low`**，严格控制 token 消耗。
  - 仅在遇到复杂时序/架构疑难且经主控判断确实必要时，才临时提升 reasoning effort。
- **单单元交付**：多阶段任务每次交付一个明确单元，验证通过并提交后，再推进下一单元。

## 3. Vivado / Vitis 项目的 Git 管理规范

本项目采用 **Script-Driven / Out-of-Source** 方式管理，严禁将 IDE 生成的工程垃圾文件纳入版本控制：

- **纳入 Git 追踪的内容（Single Source of Truth）**：
  - `rtl/`：自研或轻量胶水 Verilog/SystemVerilog 源码
  - `ip/`：最小化的本地定制 IP 源码（仅保留 HDL 与必要打包脚本，不提交缓存与综合产物）
  - `constr/`：`.xdc` 引脚与时序约束文件
  - `scripts/`：可复现建工程的 Vivado Tcl（建工程、建 BD、综合、实现、导出 `.xsa`/`.bit`）与 Vitis 构建/下载脚本
  - `sim/`：仿真 Testbench、图像转换脚本及小体积测试激励
  - `sw/`：Vitis 裸机 C/H 源码与链接脚本（不含 BSP 生成物与 `.elf`）
  - `docs/`、`README.md`、`AGENTS.md`、`.gitignore`
- **绝不纳入 Git 的内容（已由 `.gitignore` 屏蔽）**：
  - `build/`（所有 Vivado/Vitis 生成工程、`.xpr`、`.runs`、`.cache`、`.gen`、`.bit`、`.xsa`、`.elf` 等统一放此目录）
  - `refs/`（外部参考仓库，各自含独立 `.git`）
  - `.codex-tasks/`（Codex 调度日志与临时任务文件）
  - `.envrc`（含本机路径与许可证路径）
- **BD（Block Design）变更原则**：所有 Block Design 修改必须落盘为 `scripts/` 下的 Tcl（如 `write_bd_tcl` 或参数化重建脚本），确保删除 `build/` 后可一键重建。

## Collaboration Routing (Antigravity / agy only)

- **Applies ONLY to Antigravity (`agy`) acting as the front-end orchestrator.**
- For every engineering task in this repository (code reading/tracing, edits, bug fixes, feature implementation, refactoring, architecture/patch review), collaboration mode is enabled by default: load and follow the `codex-worker` skill (`SKILL.md`) starting at **Stage 0: TRIAGE & ROUTE** before reading business source files.
- Skip `codex-worker` only for pure general-knowledge Q&A unrelated to this repository, or when the user explicitly opts out for the current turn.
- First response to any engineering task must begin with the `[TASK: ...] [ROUTE: ...] [ATTEMPT: ...] [EFFORT: ...]` header so activation is observable.
- **If you are running as a Codex CLI worker (`codex exec`)**: ignore this section completely; follow only the supplied task spec and never invoke `codex-worker` or `run-codex.*`.

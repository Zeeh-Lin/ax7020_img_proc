`timescale 1ns/1ps
// RGB888 only. Hold configuration stable across the VSYNC sampling window.
module img_proc_top #(
    parameter WIDTH = 800, HEIGHT = 600, BITS = 8
) (
    input wire pclk, rst_n,
    input wire [1:0] cfg_mode,
    input wire cfg_split_en, in_vsync, in_hsync, in_de,
    input wire [23:0] in_data,
    output reg out_vsync, out_hsync, out_de,
    output reg [23:0] out_data
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] mode_s1, mode_s2;
    (* ASYNC_REG = "TRUE" *) reg split_s1, split_s2;
    // Compare consecutive synchronized samples, keeping stage one isolated.
    reg [2:0] stable_cfg, previous_cfg;
    reg [1:0] active_mode;
    wire stable = {mode_s2,split_s2} == previous_cfg;
    reg active_split_en, in_vsync_d1;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            {mode_s1, mode_s2, active_mode, stable_cfg, previous_cfg} <= 0;
            {split_s1, split_s2, active_split_en, in_vsync_d1} <= 0;
        end else begin
            mode_s1 <= cfg_mode;
            mode_s2 <= mode_s1;
            split_s1 <= cfg_split_en;
            split_s2 <= split_s1;
            in_vsync_d1 <= in_vsync;
            previous_cfg <= {mode_s2,split_s2};
            if (stable) stable_cfg <= {mode_s2,split_s2};
            if (in_vsync)
                {active_mode,active_split_en} <= stable ? {mode_s2,split_s2} : stable_cfg;
        end
    end

    // Measure line period from DE. HS provides a seed during initial blanking.
    reg prev_de, prev_hs, seen_hs, seen_de, pending, deferred_vs;
    reg [15:0] h_total, elapsed, hs_age, rise_delay, fall_delay, remaining;
    integer lines;
    wire line_start = in_de && !prev_de && (!seen_de || elapsed >= WIDTH[15:0]);
    wire vs_start = in_vsync && !in_vsync_d1;
    wire flush_start = pending && elapsed == h_total;
    wire sobel_flush_de = flush_start || remaining != 0;
    wire busy = pending || sobel_flush_de;
    wire frame_rst = (vs_start || deferred_vs) && !busy;
    reg line_vs;
    reg [2:0] flush_pipe, reset_pipe;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            {prev_de,prev_hs,seen_hs,seen_de,pending,deferred_vs,line_vs} <= 0;
            {elapsed,hs_age,rise_delay,fall_delay,remaining,flush_pipe,reset_pipe} <= 0;
            h_total <= WIDTH[15:0];
            lines <= 0;
        end else begin
            prev_de <= in_de;
            prev_hs <= in_hsync;
            flush_pipe <= {flush_pipe[1:0],sobel_flush_de};
            reset_pipe <= {reset_pipe[1:0],frame_rst};
            deferred_vs <= (vs_start || deferred_vs) && busy;
            hs_age <= hs_age + 1'b1;
            if (in_hsync && !prev_hs) begin
                if (seen_hs && !seen_de) h_total <= hs_age;
                seen_hs <= 1;
                hs_age <= 1;
            end
            elapsed <= elapsed + 1'b1;
            if (frame_rst) begin
                lines <= 0;
                seen_de <= 0;
            end else if (line_start) begin
                if (seen_de) h_total <= elapsed;
                seen_de <= 1;
                elapsed <= 1;
                lines <= lines + 1;
                if (lines == HEIGHT-1) pending <= 1;
            end
            if (flush_start) begin
                pending <= 0;
                remaining <= WIDTH[15:0] - 1'b1;
            end else if (remaining != 0) remaining <= remaining - 1'b1;

            // Delay both VS edges independently, including sub-line pulses.
            if (vs_start) rise_delay <= h_total;
            else if (rise_delay != 0) rise_delay <= rise_delay - 1'b1;
            if (!in_vsync && in_vsync_d1) fall_delay <= h_total;
            else if (fall_delay != 0) fall_delay <= fall_delay - 1'b1;
            if (rise_delay == 2) line_vs <= 1;
            if (fall_delay == 2) line_vs <= 0;
        end
    end

    wire [23:0] prev_rgb, unused_taps;
    shift_register #(24, WIDTH, 1) rgb_line(
        pclk, in_de || sobel_flush_de, rst_n, frame_rst, in_data, prev_rgb, unused_taps);
    reg [239:0] sobel_original;
    wire unused_rgb_de, unused_rgb_vs, unused_sobel_vs, sobel_de;
    wire csc_href, csc_vsync, equ_href, equ_vsync;
    wire [7:0] csc_y, csc_u, csc_v, equ_y, sobel_y;
    wire [23:0] equ_rgb;
    reg [7:0] u_d1, v_d1;
    isp_csc #(.BITS(BITS), .WIDTH(WIDTH), .HEIGHT(HEIGHT)) csc (
        .pclk(pclk), .rst_n(rst_n), .in_href(in_de), .in_vsync(in_vsync),
        .in_r(in_data[23:16]), .in_g(in_data[15:8]), .in_b(in_data[7:0]),
        .out_href(csc_href), .out_vsync(csc_vsync),
        .out_y(csc_y), .out_u(csc_u), .out_v(csc_v));
    vip_hist_equ #(.BITS(BITS), .WIDTH(WIDTH), .HEIGHT(HEIGHT)) hist (
        .pclk(pclk), .rst_n(rst_n), .equ_min(8'd0), .equ_max(8'd255),
        .in_href(csc_href), .in_vsync(csc_vsync), .in_data(csc_y),
        .out_href(equ_href), .out_vsync(equ_vsync), .out_data(equ_y));
    vip_yuv2rgb #(.BITS(BITS), .WIDTH(WIDTH), .HEIGHT(HEIGHT)) rgb (
        .pclk(pclk), .rst_n(rst_n), .in_href(equ_href), .in_vsync(equ_vsync),
        .in_y(equ_y), .in_u(u_d1), .in_v(v_d1),
        .out_r(equ_rgb[23:16]), .out_g(equ_rgb[15:8]), .out_b(equ_rgb[7:0]),
        .out_href(unused_rgb_de), .out_vsync(unused_rgb_vs));
    vip_sobel #(.BITS(BITS), .WIDTH(WIDTH), .HEIGHT(HEIGHT)) sobel (
        .pclk(pclk), .rst_n(rst_n), .in_href(csc_href), .in_vsync(reset_pipe[2]),
        .flush_en(flush_pipe[2]), .in_data(csc_y), .out_data(sobel_y), .out_href(sobel_de), .out_vsync(unused_sobel_vs));

    // Align all branches at stage 10. DE masks uninitialized pixel storage.
    reg [9:0] vs, hs, de;
    reg [239:0] original;
    reg [55:0] gray;
    reg [47:0] equalized;
    always @(posedge pclk) begin
        {u_d1,v_d1} <= {csc_u,csc_v};
        sobel_original <= {sobel_original[215:0],prev_rgb};
        original <= {original[215:0],in_data};
        gray <= {gray[47:0],csc_y};
        equalized <= {equalized[23:0],equ_rgb};
    end

    integer x_cnt;
    reg line_active;
    reg [9:0] delayed_vs;
    reg [8:0] draining;
    reg [1:0] out_mode;
    reg out_split_en;
    wire is_sobel = out_mode == 3;
    wire eff_de = is_sobel ? sobel_de : de[9];
    wire eff_vs = is_sobel ? delayed_vs[9] : vs[9];
    wire [23:0] orig_rgb_d10 = original[239:216];
    wire [23:0] split_rgb = is_sobel ? sobel_original[239:216] : orig_rgb_d10;
    reg [23:0] proc_rgb;
    always @* begin
        case (out_mode)
            2'd1: proc_rgb = {3{gray[55:48]}};
            2'd2: proc_rgb = equalized[47:24];
            2'd3: proc_rgb = {3{sobel_y}};
            default: proc_rgb = orig_rgb_d10;
        endcase
    end

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            {vs,hs,de,delayed_vs,draining,line_active,out_mode,out_split_en} <= 0;
            {out_vsync,out_hsync,out_de,out_data} <= 0;
            x_cnt <= 0;
        end else begin
            delayed_vs <= {delayed_vs[8:0],line_vs};
            draining <= {draining[7:0],busy};
            // Preserve raw VS timing on exit unless a flush is still in flight.
            if ((vs[8] && (!is_sobel || !draining[8])) || (is_sobel && delayed_vs[8]))
                {out_mode,out_split_en} <= {active_mode,active_split_en};
            vs <= {vs[8:0],in_vsync};
            hs <= {hs[8:0],in_hsync};
            de <= {de[8:0],in_de};
            {out_vsync,out_hsync,out_de} <= {eff_vs,hs[9],eff_de};
            if (eff_vs || hs[9] || x_cnt == WIDTH-1) begin
                x_cnt <= 0;
                line_active <= 0;
            end else if (line_active || eff_de) begin
                line_active <= 1;
                x_cnt <= x_cnt + 1;
            end

            if (!eff_de)
                out_data <= 0;
            else if (out_split_en && out_mode != 0 && x_cnt <= WIDTH/2)
                out_data <= x_cnt < WIDTH/2-1 ? split_rgb : 24'hffffff;
            else
                out_data <= proc_rgb;
        end
    end
endmodule

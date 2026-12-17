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
    reg [1:0] active_mode;
    reg active_split_en, in_vsync_d1;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            {mode_s1, mode_s2, active_mode} <= 0;
            {split_s1, split_s2, active_split_en, in_vsync_d1} <= 0;
        end else begin
            mode_s1 <= cfg_mode;
            mode_s2 <= mode_s1;
            split_s1 <= cfg_split_en;
            split_s2 <= split_s1;
            in_vsync_d1 <= in_vsync;
            if (in_vsync && !in_vsync_d1) begin
                active_mode <= mode_s2;
                active_split_en <= split_s2;
            end
        end
    end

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
        .out_href(), .out_vsync());
    vip_sobel #(.BITS(BITS), .WIDTH(WIDTH), .HEIGHT(HEIGHT)) sobel (
        .pclk(pclk), .rst_n(rst_n), .in_href(csc_href), .in_vsync(csc_vsync),
        .in_data(csc_y), .out_data(sobel_y), .out_href(), .out_vsync());

    // Align all branches at stage 10. DE masks uninitialized pixel storage.
    reg [9:0] vs, hs, de;
    reg [239:0] original;
    reg [55:0] gray;
    reg [47:0] equalized;
    always @(posedge pclk) begin
        {u_d1,v_d1} <= {csc_u,csc_v};
        original <= {original[215:0],in_data};
        gray <= {gray[47:0],csc_y};
        equalized <= {equalized[23:0],equ_rgb};
    end

    reg [11:0] x_cnt;
    wire [23:0] orig_rgb_d10 = original[239:216];
    reg [23:0] proc_rgb;
    always @* begin
        case (active_mode)
            2'd1: proc_rgb = {3{gray[55:48]}};
            2'd2: proc_rgb = equalized[47:24];
            2'd3: proc_rgb = {3{sobel_y}};
            default: proc_rgb = orig_rgb_d10;
        endcase
    end

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            {vs,hs,de} <= 0;
            {out_vsync,out_hsync,out_de,out_data} <= 0;
            x_cnt <= 0;
        end else begin
            vs <= {vs[8:0],in_vsync};
            hs <= {hs[8:0],in_hsync};
            de <= {de[8:0],in_de};
            {out_vsync,out_hsync,out_de} <= {vs[9],hs[9],de[9]};
            if (vs[9] || !de[9])
                x_cnt <= 0;
            else
                x_cnt <= x_cnt + 1'b1;

            if (!de[9])
                out_data <= 0;
            else if (active_split_en && active_mode != 0 && x_cnt <= WIDTH/2)
                out_data <= x_cnt < WIDTH/2-1 ? orig_rgb_d10 : 24'hffffff;
            else
                out_data <= proc_rgb;
        end
    end
endmodule

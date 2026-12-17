/*************************************************************************
    > File Name: vip_yuv2rgb.v
    > Author: bxq
    > Mail: 544177215@qq.com
    > Created Time: Thu 21 Jan 2021 21:50:04 GMT
 ************************************************************************/
`timescale 1 ns / 1 ps

/*
 * VIP - YUV convert RGB
 * BUG not support 10bit
 */

module vip_yuv2rgb
#(
	parameter BITS = 8,
	parameter WIDTH = 1280,
	parameter HEIGHT = 960
)
(
	input pclk,
	input rst_n,

	input in_href,
	input in_vsync,
	input [BITS-1:0] in_y,
	input [BITS-1:0] in_u,
	input [BITS-1:0] in_v,

	output out_href,
	output out_vsync,
	output [BITS-1:0] out_r,
	output [BITS-1:0] out_g,
	output [BITS-1:0] out_b
);

    initial if (WIDTH < 1 || HEIGHT < 1 || BITS != 8) $error("Expected RGB888 frame");
    reg signed [8:0] u_off, v_off;
    reg [7:0] in_y_reg;
    reg signed [19:0] base, rv, gu, gv, bu, red, green, blue;
    reg [23:0] rgb_q;
    function [7:0] clamp;
        input signed [19:0] value;
        begin
            clamp = value < 0 ? 0 : value > 255 ? 8'd255 : value[7:0];
        end
    endfunction

    // Full-range BT.601, Q9. Valid bits mask the unreset DSP pipeline.
    always @(posedge pclk) begin
        in_y_reg <= in_y;
        u_off <= $signed({1'b0,in_u}) - 9'sd128;
        v_off <= $signed({1'b0,in_v}) - 9'sd128;
        base <= {3'b0,in_y_reg,9'd256};
        rv <= 20'sd718 * v_off;
        gu <= 20'sd176 * u_off;
        gv <= 20'sd366 * v_off;
        bu <= 20'sd907 * u_off;
        red <= (base + rv) >>> 9;
        green <= (base - gu - gv) >>> 9;
        blue <= (base + bu) >>> 9;
        rgb_q <= {clamp(red),clamp(green),clamp(blue)};
    end
    reg [3:0] href_r, vsync_r;
    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) {href_r,vsync_r} <= 0;
        else begin
            href_r <= {href_r[2:0],in_href};
            vsync_r <= {vsync_r[2:0],in_vsync};
        end
    end
    assign out_href = href_r[3];
    assign out_vsync = vsync_r[3];
    assign {out_r,out_g,out_b} = out_href ? rgb_q : 0;
endmodule

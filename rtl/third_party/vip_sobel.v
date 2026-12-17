/*************************************************************************
    > File Name: vip_sobel.v
    > Author: bxq
    > Mail: 544177215@qq.com
    > Created Time: Thu 21 Jan 2021 21:50:04 GMT
 ************************************************************************/
`timescale 1 ns / 1 ps

// Gx:
// [-1, 0, +1]
// [-2, 0, +2]
// [-1, 0, +1]
//
// Gy:
// [+1,+2, +1]
// [ 0, 0,  0]
// [-1,-2, -1]
//
// 3x3 pixel
// [p11,p12,p13]
// [p21,p22,p23]
// [p31,p32,p33]
//
// gx1 = {2'b0,p11} + {1'b0,p21,1'b0} + {2'b0,p31}
// gx3 = {2'b0,p13} + {1'b0,p23,1'b0} + {2'b0,p33}
// gy1 = {2'b0,p11} + {1'b0,p12,1'b0} + {2'b0,p13}
// gy3 = {2'b0,p31} + {1'b0,p32,1'b0} + {2'b0,p33}
// gx = gx1 > gx3 ? gx1 - gx3 : gx3 - gx1
// gy = gy1 > gy3 ? gy1 - gy3 : gy3 - gy1
// g = gx + gy
module vip_sobel
#(
	parameter BITS = 8,
	parameter WIDTH = 640,
	parameter HEIGHT = 480
)
(
	input pclk,
	input rst_n,

	input in_href, flush_en,
	input in_vsync,
	input [BITS-1:0] in_data,

	output out_href,
	output out_vsync,
	output [BITS-1:0] out_data
);

    integer row_cnt, col_cnt;
    reg prev_vs, right_pad;
    wire frame_rst = in_vsync && !prev_vs;
    wire step = flush_en || (in_href && row_cnt < HEIGHT);
    wire [BITS-1:0] tap1x, tap0x, unused_shift;
    wire [BITS-1:0] bottom = flush_en ? 0 : in_data;
    wire [BITS-1:0] middle = row_cnt == 0 ? 0 : tap0x;
    wire [BITS-1:0] top = row_cnt < 2 ? 0 : tap1x;
    shift_register #(BITS, WIDTH, 2) line2buf(
        pclk, step, rst_n, frame_rst, bottom, unused_shift, {tap1x,tap0x});

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            prev_vs <= 0;
            right_pad <= 0;
            row_cnt <= 0;
            col_cnt <= 0;
        end else begin
            prev_vs <= in_vsync;
            right_pad <= step && col_cnt == WIDTH-1;
            if (frame_rst) begin
                row_cnt <= 0;
                col_cnt <= 0;
            end else if (step) begin
                if (col_cnt == WIDTH-1) begin
                    col_cnt <= 0;
                    row_cnt <= row_cnt + 1;
                end else col_cnt <= col_cnt + 1;
            end
        end
    end

    // The extra shift forms the final window without advancing either RAM.
    reg [BITS-1:0] p11,p12,p13,p21,p22,p23,p31,p32,p33;
    always @(posedge pclk) begin
        if (step || right_pad) begin
            {p11,p21,p31} <= right_pad ? 0 : {bottom,middle,top};
            {p12,p22,p32,p13,p23,p33} <= step && col_cnt == 0
                ? 0 : {p11,p21,p31,p12,p22,p32};
        end
    end

    reg [BITS+1:0] gx1,gx3,gy1,gy3,gx,gy;
	reg [BITS+2:0] g;
	reg [BITS-1:0] out, aligned;
	always @ (posedge pclk or negedge rst_n) begin
		if (!rst_n) begin
			gx1 <= 0;
			gx3 <= 0;
			gy1 <= 0;
			gy3 <= 0;
			gx <= 0;
			gy <= 0;
			g <= 0;
			out <= 0;
			aligned <= 0;
		end
		else begin
			gx1 <= {2'b0,p11} + {1'b0,p21,1'b0} + {2'b0,p31};
			gx3 <= {2'b0,p13} + {1'b0,p23,1'b0} + {2'b0,p33};
			gy1 <= {2'b0,p11} + {1'b0,p12,1'b0} + {2'b0,p13};
			gy3 <= {2'b0,p31} + {1'b0,p32,1'b0} + {2'b0,p33};
			gx <= gx1 > gx3 ? gx1 - gx3 : gx3 - gx1;
			gy <= gy1 > gy3 ? gy1 - gy3 : gy3 - gy1;
			g <= gx + gy;
			aligned <= out;
			out <= |g[BITS+2:BITS] ? {BITS{1'b1}} : g[BITS-1:0];
		end
	end
	
	localparam DLY_CLK = 7;
	reg [DLY_CLK-1:0] href_dly;
	reg [DLY_CLK-1:0] vsync_dly;
	always @ (posedge pclk or negedge rst_n) begin
		if (!rst_n) begin
			href_dly <= 0;
			vsync_dly <= 0;
		end
		else begin
			href_dly <= {href_dly[DLY_CLK-2:0], step && row_cnt != 0};
			vsync_dly <= {vsync_dly[DLY_CLK-2:0], in_vsync};
		end
	end
	
	assign out_href = href_dly[DLY_CLK-1];
	assign out_vsync = vsync_dly[DLY_CLK-1];
	assign out_data = out_href ? aligned : {BITS{1'b0}};
endmodule

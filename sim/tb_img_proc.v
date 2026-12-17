`timescale 1ns/1ps
module tb_img_proc;
    localparam W=160, H=120, H_FP=8, H_SYNC=16, H_BP=16,
               V_FP=2, V_SYNC=4, V_BP=6;
    localparam LINE=W+H_FP+H_SYNC+H_BP, FRAME=LINE*(H+V_FP+V_SYNC+V_BP);
    reg clk=0, rst_n=0, vs=0, hs=0, de=0, split=0;
    reg [1:0] mode=0;
    reg [23:0] data=0, pixels[0:W*H-1];
    wire ovs, ohs, ode;
    wire [23:0] rgb;
    always #5 clk = ~clk;
    img_proc_top #(.WIDTH(W),.HEIGHT(H)) dut (
        .pclk(clk),.rst_n(rst_n),.cfg_mode(mode),.cfg_split_en(split),
        .in_vsync(vs),.in_hsync(hs),.in_de(de),.in_data(data),
        .out_vsync(ovs),.out_hsync(ohs),.out_de(ode),.out_data(rgb));

    integer t, x, y, f, fd, count, hp, vp, dp;
    reg [2:0] prev;
    integer ot;
    reg [2:0] expected;
    function integer lum(input integer a,b);
        reg [23:0] pixel;
        begin
            pixel = 0;
            if (a>=0 && a<W && b>=0 && b<H) pixel=pixels[b*W+a];
            lum=(77*pixel[23:16]+150*pixel[15:8]+29*pixel[7:0])>>8;
        end
    endfunction
    function [7:0] edge_ref(input integer a,b);
        integer gx,gy,g;
        begin
            gx=lum(a+1,b-1)+2*lum(a+1,b)+lum(a+1,b+1)
              -lum(a-1,b-1)-2*lum(a-1,b)-lum(a-1,b+1);
            gy=lum(a-1,b+1)+2*lum(a,b+1)+lum(a+1,b+1)
              -lum(a-1,b-1)-2*lum(a,b-1)-lum(a+1,b-1);
            g=(gx<0?-gx:gx)+(gy<0?-gy:gy);
            edge_ref=g>255?255:g;
        end
    endfunction

    wire [23:0] neutral;
    wire neutral_de, neutral_vs;
    reg [7:0] level;
    vip_yuv2rgb inverse(clk,rst_n,1'b1,1'b0,level,8'd128,8'd128,
                        neutral_de,neutral_vs,neutral[23:16],neutral[15:8],neutral[7:0]);
    reg [7:0] want;
    initial begin
        $readmemh("test_input.hex",pixels);
        repeat (5) @(negedge clk);
        rst_n=1;
        expected=0;
        prev=0;
        for (t=0; t<6*FRAME+10+LINE; t=t+1) begin
            @(negedge clk);
            f=t/FRAME;
            x=t%LINE;
            y=(t%FRAME)/LINE;
            mode = f<2 ? f : (f<4 ? 2 : 3);
            // Request bypass and start VS immediately after the last pixel.
            if (f==6) mode=0;
            split = f==5;
            vs = f==6 || (y>=V_FP && y<V_FP+V_SYNC);
            hs = x>=H_FP && x<H_FP+H_SYNC;
            de = f<6 && y>=V_FP+V_SYNC+V_BP && x>=H_FP+H_SYNC+H_BP;
            data = de ? pixels[(y-(V_FP+V_SYNC+V_BP))*W+x-(H_FP+H_SYNC+H_BP)] : 0;
            level=t;
            ot=t-10;
            if (ot>=4*FRAME) ot=ot-LINE;
            x=ot%LINE;
            y=(ot%FRAME)/LINE;
            expected={y>=V_FP && y<V_FP+V_SYNC, x>=H_FP && x<H_FP+H_SYNC,
                      y>=V_FP+V_SYNC+V_BP && x>=H_FP+H_SYNC+H_BP};
            if (t>=4*FRAME+10 && ot<4*FRAME) expected[0]=0;
            @(posedge clk);
            #1;
            if ({ovs,ohs,ode} !== expected || (!ode && rgb !== 0)) begin
                $display("FAIL timing/blanking cycle %d",t);
                $finish;
            end
            want=t-3;
            if (t>=3 && (!neutral_de || neutral_vs || neutral !== {3{want}}))
                $fatal(1,"neutral Y=%d got %h",want,neutral);
            // Skip the extra blank line at the first Sobel transition.
            if (ot>=0 && !(t>=4*FRAME+10 && ot<4*FRAME)) begin
                if (ot%FRAME==0) begin
                    count=0; hp=0; vp=0; dp=0;
                    case (ot/FRAME)
                        0: fd=$fopen("out_bypass.hex","w");
                        1: fd=$fopen("out_gray.hex","w");
                        2: fd=0;
                        3: fd=$fopen("out_equ.hex","w");
                        4: fd=$fopen("out_sobel.hex","w");
                        5: fd=$fopen("out_split_sobel.hex","w");
                    endcase
                end
                if (ovs && !prev[2]) vp=vp+1;
                if (ohs && !prev[1]) hp=hp+1;
                if (ode && !prev[0]) dp=dp+1;
                prev={ovs,ohs,ode};
                if (ode) begin
                    if (ot/FRAME==4 && rgb !== {3{edge_ref(count%W,count/W)}})
                        $fatal(1,"Sobel pixel %d got %h expected %h",count,rgb,edge_ref(count%W,count/W));
                    count=count+1;
                    if (fd!=0) $fdisplay(fd,"%06x",rgb);
                end
                if (ot%FRAME==FRAME-1) begin
                    if (fd!=0) $fclose(fd);
                    if (count!=W*H || hp!=FRAME/LINE || vp!=1 || dp!=H) begin
                        $display("FAIL frame counts");
                        $finish;
                    end
                    $display("Frame %0d pixels=%0d HS=%0d VS=%0d DE=%0d",
                             ot/FRAME,count,hp,vp,dp);
                end
            end
        end
        $display("PASS timing");
        $finish;
    end
endmodule

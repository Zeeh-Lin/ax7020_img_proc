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
    reg [32:0] expected;
    initial begin
        $readmemh("test_input.hex",pixels);
        repeat (5) @(negedge clk);
        rst_n=1;
        expected=0;
        prev=0;
        for (t=0; t<6*FRAME+10; t=t+1) begin
            @(negedge clk);
            f=t/FRAME;
            x=t%LINE;
            y=(t%FRAME)/LINE;
            mode = f<2 ? f : (f<4 ? 2 : 3);
            split = f==5;
            vs = y>=V_FP && y<V_FP+V_SYNC;
            hs = x>=H_FP && x<H_FP+H_SYNC;
            de = f<6 && y>=V_FP+V_SYNC+V_BP && x>=H_FP+H_SYNC+H_BP;
            data = de ? pixels[(y-(V_FP+V_SYNC+V_BP))*W+x-(H_FP+H_SYNC+H_BP)] : 0;
            expected={expected[29:0],vs,hs,de};
            @(posedge clk);
            #1;
            if ({ovs,ohs,ode} !== expected[32:30] || (!ode && rgb !== 0)) begin
                $display("FAIL timing/blanking cycle %d",t);
                $finish;
            end
            if (t>=10) begin
                if ((t-10)%FRAME==0) begin
                    count=0; hp=0; vp=0; dp=0;
                    case ((t-10)/FRAME)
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
                    count=count+1;
                    if (fd!=0) $fdisplay(fd,"%06x",rgb);
                end
                if ((t-10)%FRAME==FRAME-1) begin
                    if (fd!=0) $fclose(fd);
                    if (count!=W*H || hp!=FRAME/LINE || vp!=1 || dp!=H) begin
                        $display("FAIL frame counts");
                        $finish;
                    end
                    $display("Frame %0d pixels=%0d HS=%0d VS=%0d DE=%0d",
                             (t-10)/FRAME,count,hp,vp,dp);
                end
            end
        end
        $display("PASS timing");
        $finish;
    end
endmodule

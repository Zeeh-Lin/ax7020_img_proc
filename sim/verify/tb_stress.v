`timescale 1ns/1ps
module tb_stress;
 reg clk=0,large_en=0,rst=0,v=0,h=0,d=0,s=1;
 reg [1:0] m=2;
 reg [23:0] p=24'hff0000;
 wire bv,bh,bd,sv,sh,sd;
 wire [23:0] bp,sp;
 wire he;
 wire [7:0] value;
 always #5 clk=~clk;
 img_proc_top bigdut(clk&large_en,rst,m,s,v,h,d,p,bv,bh,bd,bp);
 img_proc_top #(64,48) small_dut(clk&~large_en,rst,m,s,v,h,d,p,sv,sh,sd,sp);
 vip_hist_equ #(8,32,16) hist(clk&~large_en,rst,8'd0,8'd255,d,v,p[7:0],he,,value);
 integer i,j,k,n,bad,count,unknowns;
 reg [32:0] delays=0;
 task result;
 input warning_only;
 input integer errors;
 input [8*64-1:0] labeltext;
 begin
   if(errors==0) $display("[PASS] %0s",labeltext);
   else if(warning_only) $display("[WARN] %0s errors=%0d",labeltext,errors);
   else $display("[BUG] %0s errors=%0d",labeltext,errors);
 end
 endtask
 task tick;
 begin
   @(negedge clk);
   if(^{sv,sh,sd,sp}===1'bx) unknowns=unknowns+1;
 end
 endtask
 task sync_frame;
 begin
   d=0; v=0; repeat(16) tick;
   v=1; repeat(80) tick;
   v=0; repeat(240) tick;
 end
 endtask
 task histogram;
 input integer blanking,total,level,expected;
 integer a,b,seen,errors;
 begin
   v=1; repeat(80) tick;
   v=0; repeat(blanking-80) tick;
   p=level; seen=0; errors=0;
   for(a=0;a<(total+31)/32;a=a+1)
     for(b=0;b<40;b=b+1) begin
       d=b<32 && a*32+b<total;
       tick;
       if(he) begin
         seen=seen+1;
         if(value!==expected[7:0]) begin
           if(errors==0) $display("Histogram sample %0d actual=%0d expected=%0d",seen,value,expected);
           errors=errors+1;
         end
       end
     end
   bad=errors+(seen!=total);
 end
 endtask
 reg color_valid=0, gray_valid=0;
 reg [23:0] color=0;
 reg [7:0] gray=0;
 wire [7:0] cy,cu,cv;
 wire c_valid,c_sync,rgb_valid,gray_out;
 wire [23:0] rgb,gray_rgb;
 isp_csc #(8,64,48) csc(clk&~large_en,rst,color_valid,1'b0,
     color[23:16],color[15:8],color[7:0],c_valid,c_sync,cy,cu,cv);
 vip_yuv2rgb #(8,64,48) convert(clk&~large_en,rst,c_valid,c_sync,
     cy,cu,cv,rgb_valid,,rgb[23:16],rgb[15:8],rgb[7:0]);
 vip_yuv2rgb #(8,64,48) neutral(clk&~large_en,rst,gray_valid,1'b0,
     gray,8'd128,8'd128,gray_out,,gray_rgb[23:16],gray_rgb[15:8],gray_rgb[7:0]);

 task check_color;
 input [23:0] sample;
 integer channel;
 reg [8:0] actual,wanted;
 begin
   color=sample; color_valid=1; tick;
   color_valid=0; repeat(6) tick;
   if(rgb_valid!==1'b1 || ^rgb===1'bx) bad=bad+1;
   for(channel=0;channel<24;channel=channel+8) begin
     actual={1'b0,rgb[channel+:8]};
     wanted={1'b0,sample[channel+:8]};
     // isp_csc >> 8 truncation compounds in blue (dY + 1.772*dU), up to 2 LSB for these samples.
     if(actual>wanted+9'd2 || wanted>actual+9'd2) begin
       $display("Color sample %h actual=%h channel_lsb=%0d",sample,rgb,channel);
       bad=bad+1;
     end
   end
 end
 endtask
 initial begin
   large_en=1;
   repeat(5) @(negedge clk);
   rst=1;
   repeat(5) @(negedge clk);
   for(k=0;k<2;k=k+1) begin
     count=0; bad=0;
     for(j=0;j<628;j=j+1)
       for(i=0;i<1056;i=i+1) begin
         v=j<4; h=i>=840 && i<968; d=j>=27 && j<627 && i<800;
         delays={delays[29:0],v,h,d};
         @(negedge clk);
         if({bv,bh,bd}!==delays[32:30]) bad=bad+1;
         if(bd) begin
           if((bp===24'hffffff)!=(count%800==399 || count%800==400)) bad=bad+1;
           count=count+1;
         end else if(bp!==0) bad=bad+1;
       end
     result(0, bad+(count!=480000),"800x600 sync+10, active, divider and blanking");
   end
   large_en=0; rst=0; h=0; d=0; v=0;
   repeat(5) tick;
   rst=1; unknowns=0;
   bad=0;
   for(i=0;i<256;i=i+1) begin
     gray=i[7:0]; gray_valid=1; tick;
     gray_valid=0; repeat(3) tick;
     if(gray_out!==1'b1 || gray_rgb!=={3{gray}}) bad=bad+1;
   end
   check_color(24'hff4000);
   check_color(24'h00ff40);
   check_color(24'h4000ff);
   result(0, bad, "RTL CSC/YUV2RGB gray and color round-trip");
   histogram(320,512,250,0);
   histogram(320,512,100,0);
   histogram(120,512,200,255);
   result(1, bad,"short blank previous CDF");
   histogram(320,512,200,255);
   result(1, bad,"post-short blank counts");
   histogram(320,712,200,255);
   result(0, bad,"nominal uniform histogram baseline");
   histogram(320,512,200,255);
   result(1, bad,"extra 200 pixels normalized to 255");
   m=1; p=24'hff0000; sync_frame;
   bad=0;
   for(i=0;i<75;i=i+1) begin
     d=i<64 && i!=20;
     tick;
     if(sd && ((sp===24'hffffff)!=(i==41 || i==42))) bad=bad+1;
   end
   result(1, bad,"DE glitch divider location");
   m=0; tick; m=2; tick; v=1; tick; v=0;
   d=1; repeat(64) tick; d=0; repeat(16) tick;
   result(1, small_dut.active_mode===0,"skew captured intermediate mode 00");
   m=0; s=0; sync_frame;
   d=1; repeat(60) tick; m=1; repeat(4) tick;
   d=0; v=1; bad=0;
   repeat(10) begin
     tick;
     if(sd!==1 || sp!==p) bad=bad+1;
   end
   result(1, bad,"zero VFP trailing bypass pixels");
   v=0; d=1; repeat(30) tick;
   #2 rst=0; #1;
   bad=({sv,sh,sd,sp}!==0); unknowns=0;
   repeat(3) tick;
   rst=1; count=0;
   for(i=0;i<80;i=i+1) begin
     d=i<64; tick;
     if(sd) begin
       count=count+1;
       if(sp!==p) bad=bad+1;
     end
   end
   result(0, bad+unknowns+(count!=64),"async reset recovery and known outputs");
   $display("DONE stress");
   $finish;
 end
endmodule

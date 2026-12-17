`timescale 1ns/1ps
module tb_functional;
 reg clk=0,rst=0,vs=0,hs=0,de=0,split=0;
 reg [1:0] mode=2;
 reg [23:0] data=0, pixels[0:52223];
 wire ov,oh,od;
 wire [23:0] rgb, startup;
 wire sd;
 img_proc_top #(64,48) dut(clk,rst,mode,split,vs,hs,de,data,ov,oh,od,rgb);
 img_proc_top #(64,48) edge_start(clk,rst,2'd3,1'b0,vs,hs,de,data,,,sd,startup);
 always #5 clk=~clk;
 integer f,x,y,fd,sfd;
 initial begin
   $readmemh("../input.hex",pixels);
   sfd=$fopen("frame_start.hex","w");
   repeat(5) @(negedge clk);
   rst=1;
   repeat(5) @(negedge clk);
   for(f=0;f<17;f=f+1) begin
     fd=$fopen($sformatf("frame_%0d.hex",f),"w");
     case(f)
       1,12,13,14: mode=3;
       2,3: mode=0;
       4,5: mode=1;
       default: mode=2;
     endcase
     split=(f==3 || f==5 || f==11 || f==14);
     // Allow two lines before sync for configuration and two VFP lines for Sobel flush.
     for(y=-12;y<50;y=y+1)
       for(x=0;x<104;x=x+1) begin
         vs=y>=-10 && y< -6;
         hs=x>=72 && x<88;
         de=y>=0 && y<48 && x<64;
         data=de ? pixels[f*3072+y*64+x] : 0;
         @(negedge clk);
         if(od) $fdisplay(fd,"%06x",rgb);
         if(f==0 && sd) $fdisplay(sfd,"%06x",startup);
       end
     $fclose(fd);
   end
   $fclose(sfd);
   $display("DONE functional");
   $finish;
 end
endmodule

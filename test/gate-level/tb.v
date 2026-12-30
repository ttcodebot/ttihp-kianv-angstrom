// timing-aware bench: every pin has a real delay; loop delay = OUT + TV + IN
`timescale 1ns/1ps
module chip #(parameter NOR=0, parameter SIZE=24'h800000, parameter real TV=6.0, TH=1.5)(input cs_n, input sck, input [3:0] di, output reg [3:0] doq);
  reg [7:0] m[0:SIZE-1]; reg quad=0; integer n=0; reg [7:0] cmd=0; reg [23:0] a=0; reg [7:0] w;
  integer i;
  always @(posedge sck) if(!cs_n) begin
    if(!quad) cmd={cmd[6:0],di[0]};
    else if(n<2) cmd={cmd[3:0],di}; else if(n<8) a={a[19:0],di};
    else if(cmd==8'h02 && !NOR) begin i=(a+(n-8)/2)%SIZE; if(n[0]) m[i][3:0]=di; else m[i][7:4]=di; end
    n=n+1; end
  always @(negedge sck) if(!cs_n && quad && cmd==8'h0b && n>=12) begin doq <= #(TH) 4'bx; i=(a+(n-12)/2)%SIZE; w=m[i]; doq <= #(TV) (n[0]? w[3:0]:w[7:4]); end
  always @(posedge cs_n) begin if(!quad&&n==8&&cmd==(NOR?8'h38:8'h35)) quad=1; else if(quad&&n==2&&(cmd==8'hf5||cmd==8'hff)) quad=0; n=0; cmd=0; doq <= #(TH) 4'bx; end
endmodule
module tb; 
  real T, OUT, IN; reg clk=0, rst_n=0; reg [1:0] mode; wire [7:0] uo,uio,oe; reg [7:0] uio_d; wire [3:0] d0,d1,d2; reg [3:0] back; integer k; reg [7:0] exp[0:0]; integer limit;
  initial begin #20; forever #(T/2) clk=~clk; end
  tt_um_kianv_angstrom t(.ui_in({4'h5,1'b1,uo[2],rst_n?2'b10:mode}),.uo_out(uo),.uio_in({2'b0,back[3:2],1'b0,back[1:0],1'b0}),.uio_out(uio),.uio_oe(oe),.ena(1'b1),.clk(clk),.rst_n(rst_n));
  always @(uio) uio_d <= #(OUT) uio;
  wire [3:0] di={uio_d[5:4],uio_d[2:1]};
  chip #(.NOR(1),.SIZE(25'h1000000)) f(uio_d[0],uio_d[3],di,d0); chip a(uio_d[6],uio_d[3],di,d1); chip b(uio_d[7],uio_d[3],di,d2);
  wire [3:0] sel=!uio_d[0]?d0:!uio_d[6]?d1:!uio_d[7]?d2:4'bx;
  always @(sel) back <= #(IN) sel;
  reg [1023:0] fn; reg [31:0] ex[0:268-1]; integer bad=0,xc=0; reg [31:0] g; initial $readmemh("gl/exp.hex",ex); reg [31:0] last=0; integer cyc=0;
  initial begin if(!$value$plusargs("T=%f",T)) T=25; if(!$value$plusargs("OUT=%f",OUT)) OUT=5; if(!$value$plusargs("IN=%f",IN)) IN=5; if(!$value$plusargs("MODE=%d",mode)) mode=0; if(!$value$plusargs("LIMIT=%d",limit)) limit=60000;
    $readmemh("gl/img.hex",f.m); for(k=0;k<8388608;k=k+1) begin a.m[k]=8'ha5; b.m[k]=8'h5a; end
    repeat(20) @(posedge clk); #1 rst_n=1; end
  always @(posedge clk) begin cyc=cyc+1; if(uo[3]===1'b1 && cyc>200) begin $display("HALT at %0d",cyc); $finish; end
    if(cyc>40 && ((^uo)===1'bx || (^oe)===1'bx || (^{uio[7:6],uio[3],uio[0]})===1'bx || (^(uio&{2'b0,oe[5:4],1'b0,oe[2:1],1'b0}))===1'bx)) begin xc=xc+1; if(xc<4) $display("X at %0d uo %b uio %b oe %b",cyc,uo,uio,oe); end
    if({a.m[24'h600001],a.m[24'h600000]}==16'h600d) begin for(k=0;k<268;k=k+1) begin g={a.m[24'h400003+4*k],a.m[24'h400002+4*k],a.m[24'h400001+4*k],a.m[24'h400000+4*k]}; if(g!==ex[k]) begin bad=bad+1; if(bad<4) $display("result %0d got %h want %h",k,g,ex[k]); end end $display("DONE %0d results, %0d wrong, %0d X cycles, %0d cycles",268,bad,xc,cyc); $finish; end
    if(cyc>limit) begin $display("TIMEOUT"); $finish; end end
endmodule

`timescale 1ns / 1ps
module vending_tb;
    reg clk = 0, rst = 1, c10 = 0, c20 = 0;
    wire [2:0] amount;
    wire dispense, change;

    vending_fsm DUT (.clk(clk), .rst(rst), .c10(c10), .c20(c20),
                     .amount(amount), .dispense(dispense), .change(change));

    always #5 clk = ~clk;          // 100 MHz

    task coin10; begin @(negedge clk); c10 = 1; @(negedge clk); c10 = 0; end endtask
    task coin20; begin @(negedge clk); c20 = 1; @(negedge clk); c20 = 0; end endtask

    initial begin
        $monitor("t=%0t rst=%b amt=%b disp=%b chg=%b",
                  $time, rst, amount, dispense, change);
        #20 rst = 0;

        coin10; coin20;                 // 10+20 = 30  -> dispense
        repeat (4) @(negedge clk);

        coin10; coin10; coin10;         // 10+10+10 = 30 -> dispense
        repeat (4) @(negedge clk);

        coin20; coin20;                 // 20+20 = 40  -> dispense + change
        repeat (4) @(negedge clk);

        coin10;                         // reset mid-transaction
        @(negedge clk); rst = 1;
        @(negedge clk); rst = 0;
        repeat (4) @(negedge clk);

        $finish;
    end
endmodule

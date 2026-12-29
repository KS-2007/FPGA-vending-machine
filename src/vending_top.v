`timescale 1ns / 1ps
//=====================================================
// FSM-based Vending Machine Controller
// Target: Nexys 4 DDR  (Artix-7 XC7A100T)
// Item = Rs.30, accepts Rs.10 and Rs.20
// Outputs: LEDs + on-board 7-segment display
// Display (left to right):  A 3 0 _ _ C 1 0
//   A = amount inserted, C = change returned
//=====================================================

//------------- Clock divider: ~100 Hz enable ---------
module clk_div #(parameter DIV = 1000000)(
    input  wire clk,
    input  wire rst,
    output reg  tick
);
    reg [19:0] cnt;
    always @(posedge clk) begin
        if (rst) begin
            cnt  <= 20'd0;
            tick <= 1'b0;
        end else if (cnt == DIV-1) begin
            cnt  <= 20'd0;
            tick <= 1'b1;
        end else begin
            cnt  <= cnt + 1'b1;
            tick <= 1'b0;
        end
    end
endmodule

//------------- Debounce + rising edge detect ---------
module debounce(
    input  wire clk,
    input  wire rst,
    input  wire tick,
    input  wire btn,
    output reg  pulse
);
    reg s1, s2;              // two-FF synchroniser
    reg [2:0] shift;         // sampled every tick
    reg stable, stable_d;

    always @(posedge clk) begin
        if (rst) begin s1 <= 1'b0; s2 <= 1'b0; end
        else     begin s1 <= btn;  s2 <= s1;   end
    end

    always @(posedge clk) begin
        if (rst) begin
            shift    <= 3'b000;
            stable   <= 1'b0;
            stable_d <= 1'b0;
            pulse    <= 1'b0;
        end else begin
            stable_d <= stable;
            pulse    <= stable & ~stable_d;   // one clock wide
            if (tick) begin
                shift <= {shift[1:0], s2};
                if      (shift == 3'b111) stable <= 1'b1;
                else if (shift == 3'b000) stable <= 1'b0;
            end
        end
    end
endmodule

//------------- The FSM (Moore, 5 states) -------------
module vending_fsm(
    input  wire       clk,
    input  wire       rst,
    input  wire       c10,
    input  wire       c20,
    output reg  [2:0] amount,
    output reg        dispense,
    output reg        change
);
    localparam S0 = 3'b000,   // Rs. 0
               S1 = 3'b001,   // Rs. 10
               S2 = 3'b010,   // Rs. 20
               S3 = 3'b011,   // Rs. 30  -> dispense
               S4 = 3'b100;   // Rs. 40  -> dispense + change

    reg [2:0] state, next_state;

    // sequential block : state register
    always @(posedge clk) begin
        if (rst) state <= S0;
        else     state <= next_state;
    end

    // combinational block : next state + Moore outputs
    always @(*) begin
        next_state = state;      // defaults prevent latch inference
        dispense   = 1'b0;
        change     = 1'b0;
        amount     = state;

        case (state)
            S0: begin
                    if      (c10) next_state = S1;
                    else if (c20) next_state = S2;
                end
            S1: begin
                    if      (c10) next_state = S2;
                    else if (c20) next_state = S3;
                end
            S2: begin
                    if      (c10) next_state = S3;
                    else if (c20) next_state = S4;
                end
            S3: begin
                    dispense   = 1'b1;
                    next_state = S0;
                end
            S4: begin
                    dispense   = 1'b1;
                    change     = 1'b1;
                    next_state = S0;
                end
            default: begin
                    next_state = S0;
                    amount     = 3'b000;
                end
        endcase
    end
endmodule

//------------- Output stretcher (~0.5 s visible) -----
module pulse_stretch #(parameter HOLD = 50000000)(
    input  wire clk,
    input  wire rst,
    input  wire in,
    output reg  out
);
    reg [25:0] cnt;
    always @(posedge clk) begin
        if (rst) begin
            cnt <= 26'd0; out <= 1'b0;
        end else if (in) begin
            cnt <= HOLD;  out <= 1'b1;
        end else if (cnt != 26'd0) begin
            cnt <= cnt - 1'b1; out <= 1'b1;
        end else begin
            out <= 1'b0;
        end
    end
endmodule

//------------- Hold sale values on display (~2 s) ----
// The FSM sits in S3/S4 for only one clock, then goes
// back to S0. This module freezes the final amount and
// the change so they stay readable on the display.
module disp_hold #(parameter HOLD = 200000000)(
    input  wire       clk,
    input  wire       rst,
    input  wire [2:0] amount,    // live amount (tens of Rs)
    input  wire       disp_raw,  // high for 1 clock in S3/S4
    input  wire       coin,      // a new coin cancels the hold
    output reg  [2:0] show_amt,  // tens digit shown after "A"
    output reg  [2:0] show_chg   // tens digit shown after "C"
);
    reg [27:0] cnt;
    always @(posedge clk) begin
        if (rst) begin
            cnt      <= 28'd0;
            show_amt <= 3'd0;
            show_chg <= 3'd0;
        end else if (disp_raw) begin
            cnt      <= HOLD;
            show_amt <= amount;            // 3 or 4
            show_chg <= amount - 3'd3;     // 0 or 1  (amount - price)
        end else if (coin) begin
            cnt      <= 28'd0;
            show_chg <= 3'd0;
        end else if (cnt != 28'd0) begin
            cnt      <= cnt - 1'b1;
        end else begin
            show_amt <= amount;            // follow coins live
            show_chg <= 3'd0;
        end
    end
endmodule

//------------- 7-segment driver (multiplexed) --------
// Nexys 4 DDR: common anode, segments and anodes are
// both ACTIVE LOW. One digit is lit at a time, cycling
// fast enough (~760 Hz per digit) that all look steady.
module seg7_driver(
    input  wire       clk,
    input  wire       rst,
    input  wire [2:0] amt,       // tens digit of amount
    input  wire [2:0] chg,       // tens digit of change
    output reg  [6:0] seg,       // seg[0]=CA ... seg[6]=CG
    output wire [7:0] an,        // an[0]=rightmost digit
    output wire       dp
);
    reg  [19:0] refresh;
    wire [2:0]  sel = refresh[19:17];
    reg  [3:0]  code;

    always @(posedge clk) begin
        if (rst) refresh <= 20'd0;
        else     refresh <= refresh + 1'b1;
    end

    // which character goes on the selected digit
    always @(*) begin
        case (sel)
            3'd0:    code = 4'd0;            // change units  "0"
            3'd1:    code = {1'b0, chg};     // change tens
            3'd2:    code = 4'd11;           // "C"
            3'd5:    code = 4'd0;            // amount units  "0"
            3'd6:    code = {1'b0, amt};     // amount tens
            3'd7:    code = 4'd10;           // "A"
            default: code = 4'd15;           // blank (digits 3, 4)
        endcase
    end

    // enable only the selected digit (active low)
    assign an = ~(8'b00000001 << sel);
    assign dp = 1'b1;                        // decimal point off

    // character -> segments, pattern written as gfedcba
    always @(*) begin
        case (code)
            4'd0:    seg = ~7'b0111111;
            4'd1:    seg = ~7'b0000110;
            4'd2:    seg = ~7'b1011011;
            4'd3:    seg = ~7'b1001111;
            4'd4:    seg = ~7'b1100110;
            4'd5:    seg = ~7'b1101101;
            4'd6:    seg = ~7'b1111101;
            4'd7:    seg = ~7'b0000111;
            4'd8:    seg = ~7'b1111111;
            4'd9:    seg = ~7'b1101111;
            4'd10:   seg = ~7'b1110111;      // A
            4'd11:   seg = ~7'b0111001;      // C
            default: seg =  7'b1111111;      // blank
        endcase
    end
endmodule

//------------- Top level -----------------------------
module vending_top(
    input  wire       clk,        // 100 MHz
    input  wire       rst,        // SW0
    input  wire       c10,        // BTNL
    input  wire       c20,        // BTNR
    output wire [2:0] amount,     // LED0-LED2
    output wire       dispense,   // LED8
    output wire       change,     // LED9
    output wire [6:0] seg,        // 7-seg CA-CG
    output wire [7:0] an,         // 7-seg AN0-AN7
    output wire       dp          // 7-seg decimal point
);
    wire tick, p10, p20, disp_raw, chg_raw;
    wire [2:0] show_amt, show_chg;

    clk_div  #(.DIV(1000000)) U_DIV (.clk(clk), .rst(rst), .tick(tick));

    debounce U_D10 (.clk(clk), .rst(rst), .tick(tick), .btn(c10), .pulse(p10));
    debounce U_D20 (.clk(clk), .rst(rst), .tick(tick), .btn(c20), .pulse(p20));

    vending_fsm U_FSM (.clk(clk), .rst(rst), .c10(p10), .c20(p20),
                       .amount(amount), .dispense(disp_raw), .change(chg_raw));

    pulse_stretch U_S1 (.clk(clk), .rst(rst), .in(disp_raw), .out(dispense));
    pulse_stretch U_S2 (.clk(clk), .rst(rst), .in(chg_raw),  .out(change));

    disp_hold U_HOLD (.clk(clk), .rst(rst), .amount(amount),
                      .disp_raw(disp_raw), .coin(p10 | p20),
                      .show_amt(show_amt), .show_chg(show_chg));

    seg7_driver U_SEG (.clk(clk), .rst(rst), .amt(show_amt), .chg(show_chg),
                       .seg(seg), .an(an), .dp(dp));
endmodule

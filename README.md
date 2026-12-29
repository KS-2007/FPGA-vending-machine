# FSM-Based Vending Machine (Verilog, Nexys 4 DDR)

A vending machine controller written in Verilog and built around a **Moore finite state machine**. The item costs **₹30**. The machine accepts **₹10** and **₹20** coins, dispenses the item once ₹30 or more has been inserted, and returns change when ₹40 is paid.

It targets the **Digilent Nexys 4 DDR** board (Artix-7 XC7A100T). The buttons act as coins, LEDs show the state, and the on-board 7-segment display shows the amount and the change.

## Features

- 5-state **Moore FSM** (outputs depend only on the current state)
- **Button debouncing** with a two-flip-flop synchroniser and rising-edge detection, so one press counts as one coin
- **Pulse stretching**, so the one-clock "dispense" and "change" signals stay visible on the LEDs for about 0.5 s
- **Display hold**, so the final amount and change stay on the 7-segment display for about 2 s after a sale
- **Multiplexed 7-segment driver** across 8 digits
- A **testbench** covering every coin combination and a mid-transaction reset

## State machine

```mermaid
stateDiagram-v2
    [*] --> S0
    S0: S0 (₹0)
    S1: S1 (₹10)
    S2: S2 (₹20)
    S3: S3 (₹30) dispense
    S4: S4 (₹40) dispense + change

    S0 --> S1: ₹10
    S0 --> S2: ₹20
    S1 --> S2: ₹10
    S1 --> S3: ₹20
    S2 --> S3: ₹10
    S2 --> S4: ₹20
    S3 --> S0
    S4 --> S0
```

| State | Amount | Dispense | Change |
|---|---|---|---|
| S0 | ₹0 | 0 | 0 |
| S1 | ₹10 | 0 | 0 |
| S2 | ₹20 | 0 | 0 |
| S3 | ₹30 | 1 | 0 |
| S4 | ₹40 | 1 | 1 (₹10 back) |

The FSM uses the standard two-block style: a clocked block for the state register, and a combinational block for the next state and outputs, with default assignments so no latches are inferred.

## Board I/O (Nexys 4 DDR)

| Signal | Board | Meaning |
|---|---|---|
| `clk` | 100 MHz oscillator | System clock |
| `rst` | SW0 | Reset to ₹0 |
| `c10` | BTNL | Insert ₹10 |
| `c20` | BTNR | Insert ₹20 |
| `amount[2:0]` | LED0–LED2 | Current state (amount ÷ 10) |
| `dispense` | LED8 | Item dispensed |
| `change` | LED9 | Change returned |
| `seg`, `an`, `dp` | 7-segment display | Shows `A30  C10` style readout |

**Display format** (left to right): `A` followed by the amount inserted, two blank digits, then `C` followed by the change. For example, paying ₹20 + ₹20 shows `A40  C10`.

## Design structure

| Module | Role |
|---|---|
| `clk_div` | Divides 100 MHz down to a ~100 Hz tick for debouncing |
| `debounce` | Synchronises a button, filters bounce, outputs a one-clock pulse per press |
| `vending_fsm` | The Moore state machine |
| `pulse_stretch` | Holds dispense/change LEDs on for ~0.5 s |
| `disp_hold` | Freezes the amount and change on the display for ~2 s after a sale |
| `seg7_driver` | Multiplexes the 8-digit common-anode 7-segment display |
| `vending_top` | Connects everything to the board pins |

## Files

| File | Purpose |
|---|---|
| `src/vending_top.v` | All design modules and the top level |
| `sim/vending_tb.v` | Testbench for `vending_fsm` |
| `constraints/nexys4ddr.xdc` | Pin assignments for the Nexys 4 DDR |

## Simulation

The testbench drives the FSM through:
1. ₹10 + ₹20 → dispense
2. ₹10 + ₹10 + ₹10 → dispense
3. ₹20 + ₹20 → dispense and change
4. ₹10 then reset → back to ₹0

To run it in Vivado: add `sim/vending_tb.v` as a simulation source, set it as the top module, and run **Behavioral Simulation**.

<!-- Add the waveform screenshot here, e.g. ![Simulation waveform](images/waveform.png) -->

## Building for the board

1. Create a new Vivado project for part **xc7a100tcsg324-1**.
2. Add `src/vending_top.v` as a design source and `constraints/nexys4ddr.xdc` as a constraint.
3. Run Synthesis → Implementation → Generate Bitstream.
4. Program the board with Hardware Manager.

## Possible improvements

- Support more coin values (e.g. ₹5) and change in more than one denomination
- Make the price configurable with switches
- Add a "cancel" button that returns the coins inserted so far

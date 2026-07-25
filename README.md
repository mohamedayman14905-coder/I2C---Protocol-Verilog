# I2C-Protocol-Verilog
A university-level I²C Master/Slave controller written in pure Verilog-2001 (FSM-based, open-drain SDA modeling), with a self-checking testbench that performs a write and a read-back transaction. Includes Quartus synthesis files and a Questa simulation flow.
# I²C Controller in Verilog

A university-level implementation of the I²C (Inter-Integrated Circuit) protocol,
written entirely in pure **Verilog-2001**. Built as a Digital Logic / FPGA course
final project, so the design favors **readability, modularity, and a clear FSM
structure** over the aggressive optimizations you'd find in a commercial IP core.

The project includes an FSM-based **Master**, an FSM-based **Slave**, and a
self-checking **testbench** that performs a byte write followed by a byte
read-back, with automatic PASS/FAIL reporting.

## Features

- Pure Verilog-2001 — no SystemVerilog, no vendor primitives (aside from a
  `pullup` gate in the testbench), no external libraries.
- Proper open-drain `inout` modeling of **SDA** (both master and slave only
  ever pull it low or release it — never drive it high directly).
- Master FSM: `IDLE → START → SEND_ADDRESS → ADDRESS_ACK → WRITE_DATA /
  READ_DATA → DATA_ACK → STOP → DONE`, with a dedicated `ERROR` state for
  missing ACKs.
- Slave FSM: START/STOP detection via edge sensing, 7-bit address matching,
  ACK generation, single-byte read/write to an internal 8-bit register, and
  correct ignoring of transactions addressed to other devices.
- Self-checking testbench: writes `0xA5` to the slave, reads it back, and
  reports `MATCH` / `MISMATCH` automatically via `$display`.
- Verified to compile cleanly in **Quartus Prime** and simulate correctly in
  **Questa / ModelSim**.

## Repository Structure

```
.
├── I2C_Master.v     # I2C master FSM (generates SCL, drives the bus)
├── I2C_Slave.v      # I2C slave FSM (address-matched, single-byte storage)
├── I2C_TB.v         # Self-checking testbench (write + read-back)
└── README.md
```

## Protocol Summary

Every transaction follows the standard I²C sequence:

```
START → 7-bit ADDRESS + R/W bit → ACK → DATA byte → ACK → STOP
```

- **START** = SDA falls while SCL is high.
- **STOP**  = SDA rises while SCL is high.
- Data on SDA may only change while SCL is low.
- After every byte, the receiver pulls SDA low for one clock pulse to ACK
  (or leaves it high to NACK).

## Module Interfaces

### `I2C_Master`

| Port         | Direction | Width | Description                              |
|--------------|-----------|-------|-------------------------------------------|
| `clk`        | input     | 1     | System clock                              |
| `rst`        | input     | 1     | Asynchronous, active-high reset           |
| `start`      | input     | 1     | Begin a new transaction                   |
| `stop`       | input     | 1     | Reserved (STOP is generated automatically)|
| `rw`         | input     | 1     | 0 = write, 1 = read                       |
| `slave_addr` | input     | 7     | Target slave address                      |
| `tx_data`    | input     | 8     | Byte to write                             |
| `rx_data`    | output    | 8     | Byte read back (valid when `data_ready=1`)|
| `busy`       | output    | 1     | High for the duration of a transaction    |
| `error`      | output    | 1     | Latched high on missing ACK               |
| `data_ready` | output    | 1     | Pulses high once `rx_data` is valid       |
| `SCL`        | output    | 1     | I²C clock line                            |
| `SDA`        | inout     | 1     | I²C data line (open-drain)                |

**Parameter:** `CLK_DIV` (default `4`) — system-clock cycles per SCL
quarter-period; controls SCL speed relative to `clk`.

### `I2C_Slave`

| Port  | Direction | Width | Description                     |
|-------|-----------|-------|----------------------------------|
| `clk` | input     | 1     | System clock                    |
| `rst` | input     | 1     | Asynchronous, active-high reset |
| `SCL` | input     | 1     | I²C clock line (driven by master)|
| `SDA` | inout     | 1     | I²C data line (open-drain)      |

**Parameter:** `SLAVE_ADDR` (default `7'h50`) — this slave's own address.

## Simulating with Questa / ModelSim

```tcl
vlib work
vmap work work

vlog -work work I2C_Master.v
vlog -work work I2C_Slave.v
vlog -work work I2C_TB.v

vopt +acc work.I2C_tb -o I2C_tb_opt
vsim I2C_tb_opt

add wave -r /*
run -all
```

> **Note:** if you invoke `vsim work.I2C_tb` directly (skipping the explicit
> `vopt +acc` step), Questa's implicit optimizer can strip debug visibility
> and collapse the design hierarchy, leaving the Structure/Objects windows
> empty. Always optimize with `+acc` (or run `vsim -voptargs="+acc"
> work.I2C_tb`) if you want to inspect internal signals in the waveform.

## Simulating with Icarus Verilog (free alternative)

```bash
iverilog -o i2c_sim I2C_Master.v I2C_Slave.v I2C_TB.v
vvp i2c_sim
gtkwave i2c_tb.vcd   # optional waveform viewer
```

## Synthesizing with Quartus

Only `I2C_Master.v` and `I2C_Slave.v` are synthesizable; `I2C_TB.v` is
simulation-only and should **not** be added as (or feed into) the top-level
design for synthesis.

1. **File → New Project Wizard** → add `I2C_Master.v` and `I2C_Slave.v`.
2. Set the desired module as top-level (or write a small wrapper `top.v` if
   you want both instantiated together on the FPGA).
3. **Processing → Start Compilation.**

## Expected Testbench Output

```
=====================================================
 I2C Master/Slave Testbench Starting
=====================================================
[40 ns] Transaction 1: WRITE 0xA5 to slave address 0x50
[... ns] Transaction 1 PASSED: byte 0xa5 written successfully
[... ns] Transaction 2: READ from slave address 0x50
[... ns] Transaction 2 PASSED: read data = 0xa5 (expected 0xA5) -> MATCH
=====================================================
 I2C Master/Slave Testbench Finished
=====================================================
```

## Customizing

- **Different slave address:** change the `SLAVE_ADDR` parameter on
  `I2C_Slave` and update `slave_addr` in the testbench to match.
- **Faster/slower SCL:** change the `CLK_DIV` parameter on `I2C_Master`.
- **Additional transactions:** repeat the `start`/`busy` handshake block in
  the testbench's `initial` block with new `tx_data`/`rw` values.

## License

This project was built for educational purposes as part of a Digital
Logic / FPGA university course. Feel free to fork, adapt, and reuse for
your own coursework.

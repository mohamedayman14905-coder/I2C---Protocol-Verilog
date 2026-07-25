`timescale 1ns/1ps

module I2C_Master #(
    parameter CLK_DIV = 4   
)(
    input            clk,
    input            rst,
    input            start,        
    input            stop,      
    input            rw,           // 0 = write , 1 = read
    input  [6:0]     slave_addr,
    input  [7:0]     tx_data,
    output reg [7:0] rx_data,
    output reg       busy,
    output reg       error,
    output reg       data_ready,
    output           SCL,
    inout            SDA //since it's Bidirectional
);

// -----------------------------------------------------------
// FSM state encoding
// -----------------------------------------------------------
    parameter  IDLE         = 4'd0,
               START_ST     = 4'd1,
               SEND_ADDRESS = 4'd2,
               ADDRESS_ACK  = 4'd3,
               WRITE_DATA   = 4'd4,
               READ_DATA    = 4'd5,
               DATA_ACK     = 4'd6,
               STOP_ST      = 4'd7,
               DONE         = 4'd8,
               ERROR_ST     = 4'd9;

    reg [3:0] state;

// -----------------------------------------------------------
// Registers
// -----------------------------------------------------------
    reg [2:0] bit_idx;       // counts a byte's bits from 7 down to 0
    reg [7:0] addr_rw_reg;   // {slave_addr, rw} shifted out MSB first
    reg [7:0] data_reg;      // byte being transmitted (write) or built (read)
    reg       rw_reg;        // latched direction for the current transaction
    reg       ack_error;     // 1 = slave did not acknowledge

    reg       sda_oe;        // 1 = master drives SDA, 0 = master releases it
    reg       sda_out;       // value master wants to drive (0 = pull low)

    // =============================================================
    // SEQUENTIAL BLOCK 1 : SCL phase / clock-divider generator
    // =============================================================
    reg [15:0] div_cnt;
    reg [1:0]  phase;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            div_cnt <= 16'd0;
            phase   <= 2'd0;
        end else begin
            if (div_cnt == CLK_DIV-1) begin
                div_cnt <= 16'd0;
                phase   <= phase + 1'b1;
            end else begin
                div_cnt <= div_cnt + 1'b1;
            end
        end
    end

    // -----------------------------------------------------------
    // COMBINATIONAL: phase-tick pulses and bus outputs
    // -----------------------------------------------------------
    wire tick = (div_cnt == 16'd0);
    wire p0   = tick && (phase == 2'd0); // just after falling edge -> setup point
    wire p2   = tick && (phase == 2'd2); // just after rising edge
    wire p3   = tick && (phase == 2'd3); // mid-high phase -> sampling point

    // SCL is forced high during IDLE / START / DONE / ERROR (bus released),
    // otherwise it toggles according to the phase counter.
    assign SCL = (state == IDLE || state == START_ST ||
                  state == DONE || state == ERROR_ST) ? 1'b1 : phase[1];

    // Open-drain style SDA driver: only ever actively pulls LOW,
    // otherwise releases the line (relies on external pull-up in the tb).
    assign SDA = (sda_oe && !sda_out) ? 1'b0 : 1'bz;

    // =============================================================
    // SEQUENTIAL BLOCK 2 : Main FSM
    // =============================================================
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state       <= IDLE;
            bit_idx     <= 3'd0;
            addr_rw_reg <= 8'h00;
            data_reg    <= 8'h00;
            rw_reg      <= 1'b0;
            ack_error   <= 1'b0;
            sda_oe      <= 1'b0;
            sda_out     <= 1'b1;
            busy        <= 1'b0;
            error       <= 1'b0;
            data_ready  <= 1'b0;
            rx_data     <= 8'h00;
        end else begin

         // ---------------------------------------------------
         // Bit-period boundary : decide/execute next action
         // ---------------------------------------------------
            if (p0) begin
                case (state)

                    IDLE: begin
                        if (start) begin
                            state       <= START_ST;
                            busy        <= 1'b1;
                            error       <= 1'b0;
                            data_ready  <= 1'b0;
                            addr_rw_reg <= {slave_addr, rw};
                            rw_reg      <= rw;
                            data_reg    <= tx_data;
                            sda_oe      <= 1'b1;
                            sda_out     <= 1'b1;   // bus idle-high before START
                        end else begin
                            sda_oe <= 1'b0;        // released while idle
                        end
                    end

                    START_ST: begin
                        // one full bit-period used to create the START condition
                        state   <= SEND_ADDRESS;
                        bit_idx <= 3'd7;
                        sda_out <= addr_rw_reg[7];
                        sda_oe  <= 1'b1;
                    end

                    SEND_ADDRESS: begin
                        if (bit_idx == 3'd0) begin
                            state  <= ADDRESS_ACK;
                            sda_oe <= 1'b0;        // release for slave ACK
                        end else begin
                            bit_idx <= bit_idx - 1'b1;
                            sda_out <= addr_rw_reg[bit_idx - 1'b1];
                            sda_oe  <= 1'b1;
                        end
                    end

                    ADDRESS_ACK: begin
                        if (ack_error) begin
                            state <= ERROR_ST;
                            error <= 1'b1;
                        end else if (rw_reg == 1'b0) begin
                            state   <= WRITE_DATA;
                            bit_idx <= 3'd7;
                            sda_out <= data_reg[7];
                            sda_oe  <= 1'b1;
                        end else begin
                            state   <= READ_DATA;
                            bit_idx <= 3'd7;
                            sda_oe  <= 1'b0;       // master releases, slave drives
                        end
                    end

                    WRITE_DATA: begin
                        if (bit_idx == 3'd0) begin
                            state  <= DATA_ACK;
                            sda_oe <= 1'b0;        // release for slave ACK
                        end else begin
                            bit_idx <= bit_idx - 1'b1;
                            sda_out <= data_reg[bit_idx - 1'b1];
                            sda_oe  <= 1'b1;
                        end
                    end

                    READ_DATA: begin
                        if (bit_idx == 3'd0) begin
                            state  <= DATA_ACK;
                            sda_oe <= 1'b0;        // master will NACK (single-byte read)
                        end else begin
                            bit_idx <= bit_idx - 1'b1;
                        end
                    end

                    DATA_ACK: begin
                        if (rw_reg == 1'b0 && ack_error) begin
                            state <= ERROR_ST;
                            error <= 1'b1;
                        end else begin
                            state   <= STOP_ST;
                            sda_oe  <= 1'b1;
                            sda_out <= 1'b0;       // ensure SDA low before STOP
                            if (rw_reg == 1'b1)
                                data_ready <= 1'b1; // read byte is now valid
                        end
                    end

                    STOP_ST: begin
                        state <= DONE;
                    end

                    DONE: begin
                        state <= IDLE;
                        busy  <= 1'b0;
                    end

                    ERROR_ST: begin
                        state   <= STOP_ST;        // still close the bus cleanly
                        sda_oe  <= 1'b1;
                        sda_out <= 1'b0;
                    end

                    default: state <= IDLE;
                endcase
            end

            // ---------------------------------------------------
            // Mid-period action : create the START condition
            // (SDA falls while SCL is held high)
            // ---------------------------------------------------
            if (p2 && state == START_ST) begin
                sda_out <= 1'b0;
            end

            // ---------------------------------------------------
            // Sampling point (middle of the SCL-high phase)
            // ---------------------------------------------------
            if (p3) begin
                case (state)
                    ADDRESS_ACK: ack_error <= SDA;      // 0 = ACK, 1 = no ACK
                    DATA_ACK:    if (rw_reg == 1'b0) ack_error <= SDA;
                    READ_DATA:   rx_data[bit_idx] <= SDA; // capture this bit
                    STOP_ST:     sda_out <= 1'b1;        // SDA rises -> STOP
                    default: ;
                endcase
            end
        end
    end

endmodule
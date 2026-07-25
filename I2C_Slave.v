`timescale 1ns/1ps

module I2C_Slave #(
    parameter [6:0] SLAVE_ADDR = 7'h50
)(
    input  clk,
    input  rst,
    input  SCL,
    inout  SDA
);

    // -----------------------------------------------------------
    // FSM state encoding
    // -----------------------------------------------------------
    localparam S_IDLE      = 3'd0,
               S_ADDR      = 3'd1,
               S_ADDR_ACK  = 3'd2,
               S_WRITE     = 3'd3,
               S_WRITE_ACK = 3'd4,
               S_READ      = 3'd5,
               S_READ_ACK  = 3'd6;

    reg [2:0] state;
    reg [2:0] bit_cnt;
    reg [7:0] shift_in;
    reg [7:0] data_reg;   // the slave's internal 8-bit storage register
    reg       rw_bit;
    reg       last_bit;   // flags "the 8th bit of the current byte was just captured"
    reg       sda_oe;
    reg       sda_out;

    // =============================================================
    // SEQUENTIAL BLOCK 1 : synchronous edge-detectors for SCL / SDA
    // =============================================================
    reg scl_prev, sda_prev;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            scl_prev <= 1'b1;
            sda_prev <= 1'b1;
        end else begin
            scl_prev <= SCL;
            sda_prev <= SDA;
        end
    end

    // -----------------------------------------------------------
    // COMBINATIONAL: edge / condition detection and SDA driver
    // -----------------------------------------------------------
    wire scl_rise   = SCL  & ~scl_prev;
    wire scl_fall   = ~SCL &  scl_prev;
    wire start_cond = SCL  &  sda_prev & ~SDA;  // SDA falls while SCL high
    wire stop_cond  = SCL  & ~sda_prev &  SDA;  // SDA rises while SCL high

    // Open-drain SDA driver: only pulls low, otherwise releases (Z)
    assign SDA = (sda_oe && !sda_out) ? 1'b0 : 1'bz;

    // =============================================================
    // SEQUENTIAL BLOCK 2 : Main FSM
    // =============================================================
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state    <= S_IDLE;
            bit_cnt  <= 3'd0;
            shift_in <= 8'h00;
            data_reg <= 8'h00;
            rw_bit   <= 1'b0;
            last_bit <= 1'b0;
            sda_oe   <= 1'b0;
            sda_out  <= 1'b1;
        end else if (stop_cond) begin
            // A STOP condition always returns the slave to idle
            state  <= S_IDLE;
            sda_oe <= 1'b0;
        end else if (start_cond) begin
            // A (repeated) START always restarts address reception
            state    <= S_ADDR;
            bit_cnt  <= 3'd7;
            shift_in <= 8'h00;
            last_bit <= 1'b0;
            sda_oe   <= 1'b0;
        end else begin
            case (state)

                S_IDLE: ; // just waiting for start_cond (handled above)

                // ---------------- Address phase -------------------
                S_ADDR: begin
                    if (scl_rise) begin
                        shift_in <= {shift_in[6:0], SDA};
                        if (bit_cnt == 3'd0)
                            last_bit <= 1'b1;   // 8th bit (RW) just captured
                        else
                            bit_cnt <= bit_cnt - 1'b1;
                    end
                    if (scl_fall && last_bit) begin
                        last_bit <= 1'b0;
                        if (shift_in[7:1] == SLAVE_ADDR) begin
                            sda_oe  <= 1'b1;
                            sda_out <= 1'b0;      // ACK: address matches
                            rw_bit  <= shift_in[0];
                            state   <= S_ADDR_ACK;
                        end else begin
                            sda_oe <= 1'b0;       // NACK: not our address
                            state  <= S_IDLE;     // ignore rest of transaction
                        end
                    end
                end

                S_ADDR_ACK: begin
                    if (scl_fall) begin
                        if (rw_bit == 1'b0) begin
                            // Master will WRITE a byte to us
                            sda_oe  <= 1'b0;
                            bit_cnt <= 3'd7;
                            state   <= S_WRITE;
                        end else begin
                            // Master wants to READ: present MSB first
                            sda_oe  <= 1'b1;
                            sda_out <= data_reg[7];
                            bit_cnt <= 3'd7;
                            state   <= S_READ;
                        end
                    end
                end

                // ---------------- Write (master -> slave) ---------
                S_WRITE: begin
                    if (scl_rise) begin
                        shift_in <= {shift_in[6:0], SDA};
                        if (bit_cnt == 3'd0)
                            last_bit <= 1'b1;
                        else
                            bit_cnt <= bit_cnt - 1'b1;
                    end
                    if (scl_fall && last_bit) begin
                        last_bit <= 1'b0;
                        data_reg <= shift_in;     // store the received byte
                        sda_oe   <= 1'b1;
                        sda_out  <= 1'b0;         // ACK the byte
                        state    <= S_WRITE_ACK;
                    end
                end

                S_WRITE_ACK: begin
                    if (scl_fall) begin
                        sda_oe <= 1'b0;           // release the bus
                        state  <= S_IDLE;
                    end
                end

                // ---------------- Read (slave -> master) -----------
                S_READ: begin
                    if (scl_fall) begin
                        if (bit_cnt == 3'd0) begin
                            sda_oe <= 1'b0;       // release for master's ACK/NACK
                            state  <= S_READ_ACK;
                        end else begin
                            bit_cnt <= bit_cnt - 1'b1;
                            sda_out <= data_reg[bit_cnt - 1'b1];
                        end
                    end
                end

                S_READ_ACK: begin
                    if (scl_fall) begin
                        state <= S_IDLE;          // transaction byte finished
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
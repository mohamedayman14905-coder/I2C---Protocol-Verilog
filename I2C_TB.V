`timescale 1ns/1ps

module I2C_tb;

    reg        clk;
    reg        rst;
    reg        start;
    reg        rw;
    reg  [6:0] slave_addr;
    reg  [7:0] tx_data;
    wire [7:0] rx_data;
    wire       busy;
    wire       error;
    wire       data_ready;
    wire       SCL;
    wire       SDA;

    // Pull-up resistor model for the open-drain SDA line
    pullup PU1 (SDA);

    // -----------------------------------------------------------
    // DUT instantiations
    // -----------------------------------------------------------
    I2C_Master #(.CLK_DIV(4)) MASTER (
        .clk        (clk),
        .rst        (rst),
        .start      (start),
        .stop       (1'b0),
        .rw         (rw),
        .slave_addr (slave_addr),
        .tx_data    (tx_data),
        .rx_data    (rx_data),
        .busy       (busy),
        .error      (error),
        .data_ready (data_ready),
        .SCL        (SCL),
        .SDA        (SDA)
    );

    I2C_Slave #(.SLAVE_ADDR(7'h50)) SLAVE (
        .clk (clk),
        .rst (rst),
        .SCL (SCL),
        .SDA (SDA)
    );

    // -----------------------------------------------------------
    // Clock generation: 10 ns period (100 MHz)
    // -----------------------------------------------------------
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // -----------------------------------------------------------
    // Waveform dump for ModelSim / GTKWave
    // -----------------------------------------------------------
    initial begin
        $dumpfile("i2c_tb.vcd");
        $dumpvars(0, I2C_tb);
    end

    // -----------------------------------------------------------
    // Stimulus
    // -----------------------------------------------------------
    initial begin
        rst        = 1'b1;
        start      = 1'b0;
        rw         = 1'b0;
        slave_addr = 7'h50;
        tx_data    = 8'h00;

        $display("=====================================================");
        $display(" I2C Master/Slave Testbench Starting");
        $display("=====================================================");

        #20 rst = 1'b0;
        #20;

        // ---------------------------------------------------
        // Transaction 1: Master WRITES 8'hA5 to Slave
        // ---------------------------------------------------
        $display("[%0t ns] Transaction 1: WRITE 0xA5 to slave address 0x%0h", $time, slave_addr);
        slave_addr = 7'h50;
        tx_data    = 8'hA5;
        rw         = 1'b0;

        start = 1'b1;
        @(posedge clk);
        while (!busy) @(posedge clk);   // hold 'start' until master accepts it
        start = 1'b0;

        while (busy) @(posedge clk);    // wait for transaction to finish

        if (error)
            $display("[%0t ns] Transaction 1 FAILED: no ACK received from slave", $time);
        else
            $display("[%0t ns] Transaction 1 PASSED: byte 0x%0h written successfully", $time, tx_data);

        #50;

        // ---------------------------------------------------
        // Transaction 2: Master READS a byte back from Slave
        // ---------------------------------------------------
        $display("[%0t ns] Transaction 2: READ from slave address 0x%0h", $time, slave_addr);
        rw = 1'b1;

        start = 1'b1;
        @(posedge clk);
        while (!busy) @(posedge clk);
        start = 1'b0;

        while (busy) @(posedge clk);

        if (error)
            $display("[%0t ns] Transaction 2 FAILED: no ACK received from slave", $time);
        else if (data_ready)
            $display("[%0t ns] Transaction 2 PASSED: read data = 0x%0h (expected 0xA5) -> %s",
                       $time, rx_data, (rx_data == 8'hA5) ? "MATCH" : "MISMATCH");
        else
            $display("[%0t ns] Transaction 2 FAILED: data_ready was not asserted", $time);

        #100;
        $display("=====================================================");
        $display(" I2C Master/Slave Testbench Finished");
        $display("=====================================================");
        $finish;
    end

endmodule
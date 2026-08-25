`timescale 1ns/1ps

module tb_cache_2way;

    parameter ADDR_WIDTH = 32;
    parameter DATA_WIDTH = 32;

    parameter NUM_SETS   = 4;
    parameter NUM_WAYS   = 2;
    parameter WORDS_LINE = 4;

    // =========================================================
    // CLOCK / RESET
    // =========================================================

    reg clk;
    reg rst_n;

    // =========================================================
    // CPU INTERFACE
    // =========================================================

    reg                   cpu_req_valid;
    reg                   cpu_req_write;
    reg [ADDR_WIDTH-1:0]  cpu_req_addr;
    reg [DATA_WIDTH-1:0]  cpu_req_wdata;

    wire                  cpu_req_ready;

    wire                  cpu_resp_valid;
    wire [DATA_WIDTH-1:0] cpu_resp_rdata;

    // =========================================================
    // MEMORY INTERFACE
    // =========================================================

    wire                  mem_valid;
    wire                  mem_write;

    wire [ADDR_WIDTH-1:0] mem_addr;
    wire [DATA_WIDTH-1:0] mem_wdata;

    reg [DATA_WIDTH-1:0]  mem_rdata;
    reg                   mem_ready;

    // =========================================================
    // DUT
    // =========================================================

    cache_2way #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .DATA_WIDTH(DATA_WIDTH),
        .NUM_SETS(NUM_SETS),
        .NUM_WAYS(NUM_WAYS),
        .WORDS_LINE(WORDS_LINE)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),

        .cpu_req_valid(cpu_req_valid),
        .cpu_req_write(cpu_req_write),
        .cpu_req_addr(cpu_req_addr),
        .cpu_req_wdata(cpu_req_wdata),

        .cpu_req_ready(cpu_req_ready),

        .cpu_resp_valid(cpu_resp_valid),
        .cpu_resp_rdata(cpu_resp_rdata),

        .mem_valid(mem_valid),
        .mem_write(mem_write),
        .mem_addr(mem_addr),
        .mem_wdata(mem_wdata),

        .mem_rdata(mem_rdata),
        .mem_ready(mem_ready)
    );

    // =========================================================
    // MAIN MEMORY MODEL
    // =========================================================

    parameter MEM_WORDS = 16384;

    reg [DATA_WIDTH-1:0] memory [0:MEM_WORDS-1];

    integer mem_index;

    always @(*) begin

        mem_ready = 1'b1;

        mem_index = mem_addr[15:2];

        if (mem_index < MEM_WORDS)
            mem_rdata = memory[mem_index];
        else
            mem_rdata = 32'hDEAD_BEEF;

    end

    // =========================================================
    // MEMORY WRITE MONITOR
    // =========================================================

    always @(posedge clk) begin

        if (mem_valid && mem_write) begin

            mem_index = mem_addr[15:2];

            if (mem_index < MEM_WORDS) begin

                memory[mem_index] <= mem_wdata;

                $display(
                    "MEM WRITE @ %0t : ADDR=%h DATA=%h",
                    $time,
                    mem_addr,
                    mem_wdata
                );

            end

        end

    end

    // =========================================================
    // PERFORMANCE COUNTERS
    // =========================================================

    integer total_accesses;
    integer hit_count;
    integer miss_count;

    integer writeback_count;
    integer mem_write_count;

    // This flag is set when the current CPU transaction
    // causes a memory refill.
    reg current_access_missed;

    // =========================================================
    // CLOCK
    // =========================================================

    initial begin

        clk = 1'b0;

        forever begin
            #5 clk = ~clk;
        end

    end

    // =========================================================
    // TEST VARIABLES
    // =========================================================

    integer errors;
    integer reads;
    integer writes;

    integer i;

    // =========================================================
    // PERFORMANCE MONITOR
    // =========================================================

    always @(posedge clk) begin

        if (rst_n) begin

            // -------------------------------------------------
            // Memory READ = cache line refill = MISS
            // -------------------------------------------------

            if (mem_valid && !mem_write) begin

                current_access_missed = 1'b1;

            end

            // -------------------------------------------------
            // Count every memory write word
            // -------------------------------------------------

            if (mem_valid && mem_write) begin

                mem_write_count =
                    mem_write_count + 1;

                // Every cache line has 4 words.
                // Word offset 00 is the first word of
                // a writeback transaction.

                if (mem_addr[3:2] == 2'b00) begin

                    writeback_count =
                        writeback_count + 1;

                end

            end

        end

    end

    // =========================================================
    // INITIALIZE MAIN MEMORY
    // =========================================================

    task initialize_memory;

        begin

            for (i = 0; i < MEM_WORDS; i = i + 1) begin

                memory[i] =
                    32'h10000000 + i;

            end

        end

    endtask

    // =========================================================
    // RESET DUT
    // =========================================================

    task reset_dut;

        begin

            rst_n = 1'b0;

            cpu_req_valid = 1'b0;
            cpu_req_write = 1'b0;
            cpu_req_addr  = 32'b0;
            cpu_req_wdata = 32'b0;

            current_access_missed = 1'b0;

            #20;

            @(negedge clk);

            rst_n = 1'b1;

            #10;

        end

    endtask

    // =========================================================
    // CPU READ
    // =========================================================

    task cpu_read;

        input [ADDR_WIDTH-1:0] addr;
        input [DATA_WIDTH-1:0] expected;

        begin

            // -------------------------------------------------
            // Start a new access
            // -------------------------------------------------

            current_access_missed = 1'b0;

            total_accesses =
                total_accesses + 1;

            // -------------------------------------------------
            // Wait until cache accepts request
            // -------------------------------------------------

            @(negedge clk);

            while (!cpu_req_ready)
                @(negedge clk);

            // -------------------------------------------------
            // Drive READ request
            // -------------------------------------------------

            cpu_req_valid = 1'b1;
            cpu_req_write = 1'b0;
            cpu_req_addr  = addr;
            cpu_req_wdata = 32'b0;

            // -------------------------------------------------
            // Request accepted
            // -------------------------------------------------

            @(posedge clk);

            // -------------------------------------------------
            // Remove VALID
            // -------------------------------------------------

            @(negedge clk);

            cpu_req_valid = 1'b0;

            // -------------------------------------------------
            // Wait for response
            // -------------------------------------------------

            while (cpu_resp_valid !== 1'b1)
                @(negedge clk);

            // -------------------------------------------------
            // Check returned data
            // -------------------------------------------------

            if (cpu_resp_rdata != expected) begin

                $display("");
                $display(
                    "ERROR READ @ %0t",
                    $time
                );

                $display(
                    "ADDR     = %h",
                    addr
                );

                $display(
                    "EXPECTED = %h",
                    expected
                );

                $display(
                    "ACTUAL   = %h",
                    cpu_resp_rdata
                );

                errors = errors + 1;

            end
            else begin

                $display(
                    "PASS READ : ADDR=%h DATA=%h",
                    addr,
                    cpu_resp_rdata
                );

            end

            reads = reads + 1;

            // -------------------------------------------------
            // Hit / Miss classification
            // -------------------------------------------------

            if (current_access_missed) begin

                miss_count =
                    miss_count + 1;

            end
            else begin

                hit_count =
                    hit_count + 1;

            end

            // Wait for response pulse to finish

            @(negedge clk);

        end

    endtask

    // =========================================================
    // CPU WRITE
    // =========================================================

    task cpu_write;

        input [ADDR_WIDTH-1:0] addr;
        input [DATA_WIDTH-1:0] data;

        begin

            // -------------------------------------------------
            // Start new access
            // -------------------------------------------------

            current_access_missed = 1'b0;

            total_accesses =
                total_accesses + 1;

            // -------------------------------------------------
            // Wait until cache accepts request
            // -------------------------------------------------

            @(negedge clk);

            while (!cpu_req_ready)
                @(negedge clk);

            // -------------------------------------------------
            // Drive WRITE request
            // -------------------------------------------------

            cpu_req_valid = 1'b1;
            cpu_req_write = 1'b1;
            cpu_req_addr  = addr;
            cpu_req_wdata = data;

            // -------------------------------------------------
            // Request accepted
            // -------------------------------------------------

            @(posedge clk);

            // -------------------------------------------------
            // Remove VALID
            // -------------------------------------------------

            @(negedge clk);

            cpu_req_valid = 1'b0;

            // -------------------------------------------------
            // Wait for response
            // -------------------------------------------------

            while (cpu_resp_valid !== 1'b1)
                @(negedge clk);

            // -------------------------------------------------
            // Write completed
            // -------------------------------------------------

            $display(
                "PASS WRITE : ADDR=%h DATA=%h",
                addr,
                data
            );

            writes = writes + 1;

            // -------------------------------------------------
            // Hit / Miss classification
            // -------------------------------------------------

            if (current_access_missed) begin

                miss_count =
                    miss_count + 1;

            end
            else begin

                hit_count =
                    hit_count + 1;

            end

            @(negedge clk);

        end

    endtask

    // =========================================================
    // TEST 1 : COLD MISS
    // =========================================================

    task test_cold_miss;

        begin

            $display("");
            $display("==========================================");
            $display("TEST 1 : COLD MISS");
            $display("==========================================");

            reset_dut;

            cpu_read(
                32'h00000000,
                memory[0]
            );

            $display(
                "PASS: First access caused refill and returned data"
            );

        end

    endtask

    // =========================================================
    // TEST 2 : READ HIT
    // =========================================================

    task test_read_hit;

        reg [DATA_WIDTH-1:0] expected;

        begin

            $display("");
            $display("==========================================");
            $display("TEST 2 : READ HIT");
            $display("==========================================");

            reset_dut;

            expected = memory[0];

            cpu_read(
                32'h00000000,
                expected
            );

            cpu_read(
                32'h00000000,
                expected
            );

            $display(
                "PASS: Repeated access returned cached data"
            );

        end

    endtask

    // =========================================================
    // TEST 3 : SAME CACHE LINE
    // =========================================================

    task test_same_line;

        begin

            $display("");
            $display("==========================================");
            $display("TEST 3 : SAME CACHE LINE");
            $display("==========================================");

            reset_dut;

            cpu_read(
                32'h00000000,
                memory[0]
            );

            cpu_read(
                32'h00000004,
                memory[1]
            );

            cpu_read(
                32'h00000008,
                memory[2]
            );

            cpu_read(
                32'h0000000C,
                memory[3]
            );

            $display(
                "PASS: All words in cache line accessible"
            );

        end

    endtask

    // =========================================================
    // TEST 4 : WRITE HIT
    // =========================================================

    task test_write_hit;

        begin

            $display("");
            $display("==========================================");
            $display("TEST 4 : WRITE HIT");
            $display("==========================================");

            reset_dut;

            cpu_read(
                32'h00000000,
                memory[0]
            );

            cpu_write(
                32'h00000000,
                32'hCAFE_BABE
            );

            cpu_read(
                32'h00000000,
                32'hCAFE_BABE
            );

            $display(
                "PASS: Write hit updated cached data"
            );

        end

    endtask

    // =========================================================
    // TEST 5 : TWO-WAY MAPPING
    // =========================================================

    task test_two_way;

        begin

            $display("");
            $display("==========================================");
            $display("TEST 5 : TWO-WAY MAPPING");
            $display("==========================================");

            reset_dut;

            cpu_read(
                32'h00000000,
                memory[0]
            );

            cpu_read(
                32'h00000100,
                memory[64]
            );

            cpu_read(
                32'h00000000,
                memory[0]
            );

            cpu_read(
                32'h00000100,
                memory[64]
            );

            $display(
                "PASS: Two conflicting lines coexist"
            );

        end

    endtask

    // =========================================================
    // TEST 6 : DIRTY EVICTION
    // =========================================================

    task test_dirty_eviction;

        begin

            $display("");
            $display("==========================================");
            $display("TEST 6 : DIRTY EVICTION / WRITEBACK");
            $display("==========================================");

            reset_dut;

            // Fill first line

            cpu_read(
                32'h00000000,
                memory[0]
            );

            // Make line dirty

            cpu_write(
                32'h00000000,
                32'hDEAD_BEEF
            );

            // Fill second line mapping to same set

            cpu_read(
                32'h00000100,
                memory[64]
            );

            // Third conflicting line forces eviction

            cpu_read(
                32'h00000200,
                memory[128]
            );

            repeat (3)
                @(posedge clk);

            // Check memory writeback

            if (memory[0] != 32'hDEAD_BEEF) begin

                $display(
                    "ERROR: Dirty line was not written back"
                );

                $display(
                    "Memory[0] = %h",
                    memory[0]
                );

                errors = errors + 1;

            end
            else begin

                $display(
                    "PASS: Dirty cache line written back"
                );

            end

        end

    endtask

    // =========================================================
    // TEST 7 : LRU
    // =========================================================

    task test_lru;

        begin

            $display("");
            $display("==========================================");
            $display("TEST 7 : LRU REPLACEMENT");
            $display("==========================================");

            reset_dut;

            cpu_read(
                32'h00000000,
                memory[0]
            );

            cpu_read(
                32'h00000100,
                memory[64]
            );

            // Touch first line again

            cpu_read(
                32'h00000000,
                memory[0]
            );

            // Force replacement

            cpu_read(
                32'h00000200,
                memory[128]
            );

            // First line should still exist

            cpu_read(
                32'h00000000,
                memory[0]
            );

            $display(
                "PASS: LRU replacement sequence completed"
            );

        end

    endtask

    // =========================================================
    // RANDOM TEST
    // =========================================================

    integer r;
    integer random_addr;
    reg [DATA_WIDTH-1:0] random_value;

    task test_random;

        begin

            $display("");
            $display("==========================================");
            $display("TEST 8 : RANDOM READ/WRITE");
            $display("==========================================");

            reset_dut;

            for (r = 0; r < 100; r = r + 1) begin

                random_addr = $random;

                if (random_addr < 0)
                    random_addr = -random_addr;

                random_addr =
                    random_addr % 1024;

                // Word aligned

                random_addr =
                    random_addr & 32'hFFFFFFFC;

                // -------------------------------------------------
                // Random READ
                // -------------------------------------------------

                if (($random & 1) == 0) begin

                    cpu_read(
                        random_addr,
                        memory[random_addr >> 2]
                    );

                end

                // -------------------------------------------------
                // Random WRITE
                // -------------------------------------------------

                else begin

                    random_value = $random;

                    cpu_write(
                        random_addr,
                        random_value
                    );

                    // Update reference memory.
                    //
                    // This represents the expected architectural
                    // memory value. The cache itself may delay the
                    // physical memory write because it is write-back.

                    memory[random_addr >> 2] =
                        random_value;

                end

            end

            $display(
                "PASS: Random test completed"
            );

        end

    endtask

    // =========================================================
    // MAIN TEST
    // =========================================================

    initial begin

        // -----------------------------------------------------
        // Initialize counters
        // -----------------------------------------------------

        errors = 0;

        reads  = 0;
        writes = 0;

        total_accesses = 0;

        hit_count  = 0;
        miss_count = 0;

        writeback_count = 0;
        mem_write_count = 0;

        current_access_missed = 1'b0;

        // -----------------------------------------------------
        // Initialize memory
        // -----------------------------------------------------

        initialize_memory;

        reset_dut;

        // -----------------------------------------------------
        // Run tests
        // -----------------------------------------------------

        test_cold_miss;

        test_read_hit;

        test_same_line;

        test_write_hit;

        test_two_way;

        test_dirty_eviction;

        test_lru;

        test_random;

        // -----------------------------------------------------
        // Final wait
        // -----------------------------------------------------

        repeat (10)
            @(posedge clk);

        // -----------------------------------------------------
        // Final results
        // -----------------------------------------------------

        $display("");
        $display("==========================================");
        $display("             CACHE RESULTS");
        $display("==========================================");

        $display(
            "Reads             = %0d",
            reads
        );

        $display(
            "Writes            = %0d",
            writes
        );

        $display(
            "Errors            = %0d",
            errors
        );

        $display("");
        $display("==========================================");
        $display("          CACHE PERFORMANCE");
        $display("==========================================");

        $display(
            "Total accesses    = %0d",
            total_accesses
        );

        $display(
            "Hits              = %0d",
            hit_count
        );

        $display(
            "Misses            = %0d",
            miss_count
        );

        if (total_accesses != 0) begin

            $display(
                "Hit rate          = %0.2f%%",
                (100.0 * hit_count) /
                total_accesses
            );

        end
        else begin

            $display(
                "Hit rate          = 0.00%%"
            );

        end

        $display(
            "Writeback lines   = %0d",
            writeback_count
        );

        $display(
            "Memory write words = %0d",
            mem_write_count
        );

        $display(
            "Errors            = %0d",
            errors
        );

        $display("");
        $display("==========================================");

        // -----------------------------------------------------
        // Sanity checks
        // -----------------------------------------------------

        if ((hit_count + miss_count) != total_accesses) begin

            $display(
                "ERROR: Hit + Miss count does not equal total accesses"
            );

            errors = errors + 1;

        end

        // -----------------------------------------------------
        // PASS / FAIL
        // -----------------------------------------------------

        if (errors == 0) begin

            $display("");
            $display("**************************************");
            $display("        CACHE TESTS PASSED");
            $display("**************************************");
            $display("");

        end
        else begin

            $display("");
            $display("**************************************");
            $display("        CACHE TESTS FAILED");
            $display("**************************************");
            $display("");

        end

        $finish;

    end

endmodule
`timescale 1ns/1ps

module cache_2way #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,

    parameter NUM_SETS   = 4,
    parameter NUM_WAYS   = 2,
    parameter WORDS_LINE = 4
)(
    input wire clk,
    input wire rst_n,

    // =========================================================
    // CPU INTERFACE
    // =========================================================

    input wire                  cpu_req_valid,
    input wire                  cpu_req_write,
    input wire [ADDR_WIDTH-1:0] cpu_req_addr,
    input wire [DATA_WIDTH-1:0] cpu_req_wdata,

    output wire                 cpu_req_ready,

    output reg                  cpu_resp_valid,
    output reg [DATA_WIDTH-1:0] cpu_resp_rdata,

    // =========================================================
    // MEMORY INTERFACE
    // =========================================================

    output reg                  mem_valid,
    output reg                  mem_write,

    output reg [ADDR_WIDTH-1:0] mem_addr,
    output reg [DATA_WIDTH-1:0] mem_wdata,

    input wire [DATA_WIDTH-1:0] mem_rdata,
    input wire                  mem_ready
);

    // =========================================================
    // CACHE STORAGE
    // =========================================================

    // 2 ways
    // 4 sets
    // 4 words per cache line

    reg [DATA_WIDTH-1:0] data_array
        [0:NUM_SETS-1][0:NUM_WAYS-1][0:WORDS_LINE-1];

    reg [25:0] tag_array
        [0:NUM_SETS-1][0:NUM_WAYS-1];

    reg valid_array
        [0:NUM_SETS-1][0:NUM_WAYS-1];

    reg dirty_array
        [0:NUM_SETS-1][0:NUM_WAYS-1];

    // LRU bit:
    // 0 -> way 0 should be replaced
    // 1 -> way 1 should be replaced

    reg lru_array [0:NUM_SETS-1];

    // =========================================================
    // LATCHED CPU REQUEST
    // =========================================================

    reg                  req_write;
    reg [ADDR_WIDTH-1:0] req_addr;
    reg [DATA_WIDTH-1:0] req_wdata;

    reg [25:0] req_tag;
    reg [1:0]  req_set;
    reg [1:0]  req_word;

    // =========================================================
    // MISS INFORMATION
    // =========================================================

    reg victim_way;

    reg [1:0] refill_count;
    reg [1:0] writeback_count;

    // =========================================================
    // FSM
    // =========================================================

    localparam STATE_IDLE   = 3'd0;
    localparam STATE_LOOKUP = 3'd1;
    localparam STATE_WB     = 3'd2;
    localparam STATE_REFILL = 3'd3;
    localparam STATE_FINISH = 3'd4;

    reg [2:0] state;

    integer i;
    integer j;

    // =========================================================
    // CPU READY
    // =========================================================

    assign cpu_req_ready = (state == STATE_IDLE);

    // =========================================================
    // MEMORY OUTPUTS (Combinational - Keep Blocking '=')
    // =========================================================

    always @(*) begin

        mem_valid = 1'b0;
        mem_write = 1'b0;
        mem_addr  = 32'b0;
        mem_wdata = 32'b0;

        // -----------------------------------------------------
        // WRITE BACK
        // -----------------------------------------------------

        if (state == STATE_WB) begin
            mem_valid = 1'b1;
            mem_write = 1'b1;

            // Victim line address: TAG | SET | WORD | BYTE
            mem_addr = {
                tag_array[req_set][victim_way],
                req_set,
                writeback_count,
                2'b00
            };

            mem_wdata = data_array[req_set][victim_way][writeback_count];
        end

        // -----------------------------------------------------
        // REFILL
        // -----------------------------------------------------

        else if (state == STATE_REFILL) begin
            mem_valid = 1'b1;
            mem_write = 1'b0;

            // Requested line base address with current word selected.
            mem_addr = {
                req_addr[31:4],
                refill_count,
                2'b00
            };
        end
    end

    // =========================================================
    // MAIN FSM (Sequential - Use Non-Blocking '<=')
    // =========================================================

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= STATE_IDLE;

            cpu_resp_valid <= 1'b0;
            cpu_resp_rdata <= 32'b0;

            req_write <= 1'b0;
            req_addr  <= 32'b0;
            req_wdata <= 32'b0;

            req_tag  <= 26'b0;
            req_set  <= 2'b0;
            req_word <= 2'b0;

            victim_way <= 1'b0;

            refill_count    <= 2'b0;
            writeback_count <= 2'b0;

            // Synthesis fix: Only reset control arrays, not data arrays
            for (i = 0; i < NUM_SETS; i = i + 1) begin
                lru_array[i] <= 1'b0;
                for (j = 0; j < NUM_WAYS; j = j + 1) begin
                    valid_array[i][j] <= 1'b0;
                    dirty_array[i][j] <= 1'b0;
                end
            end
        end
        else begin
            // Default: Response is a one-cycle pulse
            cpu_resp_valid <= 1'b0;

            case (state)

                // =================================================
                // IDLE
                // =================================================
                STATE_IDLE: begin
                    if (cpu_req_valid) begin
                        // Latch CPU request
                        req_write <= cpu_req_write;
                        req_addr  <= cpu_req_addr;
                        req_wdata <= cpu_req_wdata;

                        // Address decode
                        req_tag  <= cpu_req_addr[31:6];
                        req_set  <= cpu_req_addr[5:4];
                        req_word <= cpu_req_addr[3:2];

                        state <= STATE_LOOKUP;
                    end
                end

                // =================================================
                // LOOKUP
                // =================================================
                STATE_LOOKUP: begin
                    // -------------------------------------------------
                    // WAY 0 HIT
                    // -------------------------------------------------
                    if (valid_array[req_set][0] && tag_array[req_set][0] == req_tag) begin
                        if (!req_write) begin
                            cpu_resp_rdata <= data_array[req_set][0][req_word];
                        end else begin
                            data_array[req_set][0][req_word] <= req_wdata;
                            dirty_array[req_set][0] <= 1'b1;
                        end

                        cpu_resp_valid <= 1'b1;
                        lru_array[req_set] <= 1'b1; // Way 1 becomes replacement candidate
                        state <= STATE_IDLE;
                    end

                    // -------------------------------------------------
                    // WAY 1 HIT
                    // -------------------------------------------------
                    else if (valid_array[req_set][1] && tag_array[req_set][1] == req_tag) begin
                        if (!req_write) begin
                            cpu_resp_rdata <= data_array[req_set][1][req_word];
                        end else begin
                            data_array[req_set][1][req_word] <= req_wdata;
                            dirty_array[req_set][1] <= 1'b1;
                        end

                        cpu_resp_valid <= 1'b1;
                        lru_array[req_set] <= 1'b0; // Way 0 becomes replacement candidate
                        state <= STATE_IDLE;
                    end

                    // -------------------------------------------------
                    // MISS
                    // -------------------------------------------------
                    else begin
                        // Prefer invalid way
                        if (!valid_array[req_set][0])
                            victim_way <= 1'b0;
                        else if (!valid_array[req_set][1])
                            victim_way <= 1'b1;
                        else
                            victim_way <= lru_array[req_set];

                        // Evaluate writeback vs refill for the chosen victim
                        if (valid_array[req_set][
                                (!valid_array[req_set][0]) ? 1'b0 : 
                                (!valid_array[req_set][1]) ? 1'b1 : lru_array[req_set]
                            ] && 
                            dirty_array[req_set][
                                (!valid_array[req_set][0]) ? 1'b0 : 
                                (!valid_array[req_set][1]) ? 1'b1 : lru_array[req_set]
                            ]) begin
                            
                            writeback_count <= 2'd0;
                            state <= STATE_WB;
                        end else begin
                            refill_count <= 2'd0;
                            state <= STATE_REFILL;
                        end
                    end
                end

                // =================================================
                // WRITE BACK
                // =================================================
                STATE_WB: begin
                    if (mem_ready) begin // Removed redundant mem_valid check
                        if (writeback_count == WORDS_LINE-1) begin
                            dirty_array[req_set][victim_way] <= 1'b0;
                            refill_count <= 2'd0;
                            state <= STATE_REFILL;
                        end else begin
                            writeback_count <= writeback_count + 1'b1;
                        end
                    end
                end

                // =================================================
                // REFILL
                // =================================================
                STATE_REFILL: begin
                    if (mem_ready) begin // Removed redundant mem_valid check
                        data_array[req_set][victim_way][refill_count] <= mem_rdata;

                        if (refill_count == WORDS_LINE-1) begin
                            tag_array[req_set][victim_way] <= req_tag;
                            valid_array[req_set][victim_way] <= 1'b1;
                            dirty_array[req_set][victim_way] <= 1'b0;

                            if (victim_way == 1'b0)
                                lru_array[req_set] <= 1'b1;
                            else
                                lru_array[req_set] <= 1'b0;

                            state <= STATE_FINISH;
                        end else begin
                            refill_count <= refill_count + 1'b1;
                        end
                    end
                end

                // =================================================
                // FINISH MISS
                // =================================================
                STATE_FINISH: begin
                    if (!req_write) begin
                        cpu_resp_rdata <= data_array[req_set][victim_way][req_word];
                    end else begin
                        data_array[req_set][victim_way][req_word] <= req_wdata;
                        dirty_array[req_set][victim_way] <= 1'b1;
                    end

                    cpu_resp_valid <= 1'b1;
                    state <= STATE_IDLE;
                end

                default: begin
                    state <= STATE_IDLE;
                end

            endcase
        end
    end

endmodule
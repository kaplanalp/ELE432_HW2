module controller (
    // Top-level inputs and outputs from Figure 1
    input  logic       clk,
    input  logic       reset,
    input  logic [6:0] op,
    input  logic [2:0] funct3,
    input  logic       funct7b5,
    input  logic       zero,
    output logic [1:0] immsrc,
    output logic [1:0] alusrca, 
    output logic [1:0] alusrcb,
    output logic [1:0] resultsrc,
    output logic       adrsrc,
    output logic [2:0] alucontrol,
    output logic       irwrite, 
    output logic       pcwrite,
    output logic       regwrite, 
    output logic       memwrite
);

    // Internal wires for communication between sub-modules
    logic [1:0] aluop;
    logic       branch;
    logic       pcupdate;

// Sub-module 1: Main FSM
    mainfsm fsm (
        .clk(clk),              // Connect motherboard clock to chip clock
        .reset(reset),          // Connect reset
        .op(op),                // Pass the opcode to FSM so it knows what to do
        .branch(branch),        // Connect FSM branch output to internal wire
        .pcupdate(pcupdate),    // Connect FSM pcupdate output to internal wire
        .regwrite(regwrite),    // Connect to external pin
        .memwrite(memwrite),    // Connect to external pin
        .irwrite(irwrite),      // Connect to external pin
        .resultsrc(resultsrc),  // Connect to external pin
        .alusrcb(alusrcb),      // Connect to external pin
        .alusrca(alusrca),      // Connect to external pin
        .adrsrc(adrsrc),        // Connect to external pin
        .aluop(aluop)           // Connect FSM aluop output to internal wire (goes to ALU Decoder)
    );

// Sub-module 2: ALU Decoder
    aludec ad (
        .opb5(op[5]),           // Connect the 5th bit of 'op' to 'opb5'
        .funct3(funct3),        // Connect 'funct3'
        .funct7b5(funct7b5),    // Connect 'funct7b5'
        .ALUOP(aluop),          // Connect internal wire 'aluop' from FSM
        .ALUControl(alucontrol) // Connect to motherboard's 'alucontrol' output
    );

// Sub-module 3: Instruction Decoder
    instrdec id (
        .op(op),         // Connect motherboard's 'op' to chip's 'op'
        .ImmSrc(immsrc)  // Connect chip's 'ImmSrc' output to motherboard's 'immsrc' pin
    );

    // PCWrite logic based on Figure 1 (top right logic gates)
    assign pcwrite = (branch & zero) | pcupdate;

endmodule

// ---------------------------------------------------------
// Sub-module 3: Instruction Decoder (From Table 2 & Example 2)
// ---------------------------------------------------------
module instrdec (
    input  logic [6:0] op,
    output logic [1:0] ImmSrc
);

    always_comb begin
        case (op)
            7'b0110011: ImmSrc = 2'bxx; // R-type (Immediate field not used)
            7'b0010011: ImmSrc = 2'b00; // I-type ALU (e.g., addi)
            7'b0000011: ImmSrc = 2'b00; // lw (Load Word)
            7'b0100011: ImmSrc = 2'b01; // sw (Store Word)
            7'b1100011: ImmSrc = 2'b10; // beq (Branch Equal)
            7'b1101111: ImmSrc = 2'b11; // jal (Jump and Link)
            default:    ImmSrc = 2'bxx; // Unknown instruction
        endcase
    end
endmodule

// ---------------------------------------------------------
// Sub-module 2: ALU Decoder (From Table 1 & Example 1)
// ---------------------------------------------------------
module aludec (
    input  logic       opb5,
    input  logic [2:0] funct3,
    input  logic       funct7b5,
    input  logic [1:0] ALUOP,
    output logic [2:0] ALUControl
);

    logic RtypeSub;
    
    assign RtypeSub = funct7b5 & opb5; // TRUE for R-type subtract instruction

    always_comb begin
        case (ALUOP)
            2'b00: ALUControl = 3'b000; // addition
            2'b01: ALUControl = 3'b001; // subtraction
            2'b10: begin // R-type or I-type ALU
                case (funct3)
                    3'b000: begin
                        if (RtypeSub) 
                            ALUControl = 3'b001; // sub
                        else                 
                            ALUControl = 3'b000; // add, addi
                    end
                    3'b010: ALUControl = 3'b101; // slt, slti
                    3'b110: ALUControl = 3'b011; // or, ori
                    3'b111: ALUControl = 3'b010; // and, andi
                    default: ALUControl = 3'bxxx; // ???
                endcase
            end
            default: ALUControl = 3'bxxx; // ???
        endcase
    end
endmodule

// ---------------------------------------------------------
// Sub-module 1: Main FSM (From Figure 2)
// ---------------------------------------------------------
module mainfsm (
    input  logic       clk,
    input  logic       reset,
    input  logic [6:0] op,
    output logic       branch,
    output logic       pcupdate,
    output logic       regwrite,
    output logic       memwrite,
    output logic       irwrite,
    output logic [1:0] resultsrc,
    output logic [1:0] alusrcb,
    output logic [1:0] alusrca,
    output logic       adrsrc,
    output logic [1:0] aluop
);

    // Define the states exactly as they appear in Figure 2
    typedef enum logic [3:0] {
        S0_FETCH, S1_DECODE, S2_MEMADR, S3_MEMREAD, S4_MEMWB,
        S5_MEMWRITE, S6_EXECUTER, S7_ALUWB, S8_EXECUTEI, S9_JAL, S10_BEQ
    } statetype;

    statetype state, nextstate;

    // 1. State Register: Update state on every clock tick
    always_ff @(posedge clk or posedge reset) begin
        if (reset) state <= S0_FETCH;
        else       state <= nextstate;
    end

    // 2. Next State Logic: Decide where to go next
    always_comb begin
        case (state)
            S0_FETCH:   nextstate = S1_DECODE;
            S1_DECODE: begin
                case (op)
                    7'b0000011: nextstate = S2_MEMADR; // lw
                    7'b0100011: nextstate = S2_MEMADR; // sw
                    7'b0110011: nextstate = S6_EXECUTER; // R-type
                    7'b0010011: nextstate = S8_EXECUTEI; // I-type ALU
                    7'b1101111: nextstate = S9_JAL; // jal
                    7'b1100011: nextstate = S10_BEQ; // beq
                    default:    nextstate = S0_FETCH;
                endcase
            end
            S2_MEMADR: begin
                if (op == 7'b0000011)      nextstate = S3_MEMREAD;
                else if (op == 7'b0100011) nextstate = S5_MEMWRITE;
                else                       nextstate = S0_FETCH;
            end
            S3_MEMREAD:  nextstate = S4_MEMWB;
            S4_MEMWB:    nextstate = S0_FETCH;
            S5_MEMWRITE: nextstate = S0_FETCH;
            S6_EXECUTER: nextstate = S7_ALUWB;
            S7_ALUWB:    nextstate = S0_FETCH;
            S8_EXECUTEI: nextstate = S7_ALUWB;
            S9_JAL:      nextstate = S7_ALUWB;
            S10_BEQ:     nextstate = S0_FETCH;
            default:     nextstate = S0_FETCH;
        endcase
    end

    // 3. Output Logic: Set signals based on current state
    always_comb begin
        // Default values to prevent latches and simplify testing
        branch    = 1'b0;
        pcupdate  = 1'b0;
        regwrite  = 1'b0;
        memwrite  = 1'b0;
        irwrite   = 1'b0;
        resultsrc = 2'b00;
        alusrcb   = 2'b00;
        alusrca   = 2'b00;
        adrsrc    = 1'b0;
        aluop     = 2'b00;

        case (state)
            S0_FETCH: begin
                adrsrc    = 1'b0;
                irwrite   = 1'b1;
                alusrca   = 2'b00;
                alusrcb   = 2'b10;
                aluop     = 2'b00;
                resultsrc = 2'b10;
                pcupdate  = 1'b1;
            end
            S1_DECODE: begin
                alusrca = 2'b01;
                alusrcb = 2'b01;
                aluop   = 2'b00;
            end
            S2_MEMADR: begin
                alusrca = 2'b10;
                alusrcb = 2'b01;
                aluop   = 2'b00;
            end
            S3_MEMREAD: begin
                resultsrc = 2'b00;
                adrsrc    = 1'b1;
            end
            S4_MEMWB: begin
                resultsrc = 2'b01;
                regwrite  = 1'b1;
            end
            S5_MEMWRITE: begin
                resultsrc = 2'b00;
                adrsrc    = 1'b1;
                memwrite  = 1'b1;
            end
            S6_EXECUTER: begin
                alusrca = 2'b10;
                alusrcb = 2'b00;
                aluop   = 2'b10;
            end
            S7_ALUWB: begin
                resultsrc = 2'b00;
                regwrite  = 1'b1;
            end
            S8_EXECUTEI: begin
                alusrca = 2'b10;
                alusrcb = 2'b01;
                aluop   = 2'b10;
            end
            S9_JAL: begin
                alusrca   = 2'b01;
                alusrcb   = 2'b10;
                aluop     = 2'b00;
                resultsrc = 2'b00;
                pcupdate  = 1'b1;
            end
            S10_BEQ: begin
                alusrca   = 2'b10;
                alusrcb   = 2'b00;
                aluop     = 2'b01;
                resultsrc = 2'b00;
                branch    = 1'b1;
            end
        endcase
    end
endmodule